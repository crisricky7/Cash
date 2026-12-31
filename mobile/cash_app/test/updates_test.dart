import 'dart:convert';
import 'dart:io';

import 'package:cash_app/app_name.dart';
import 'package:cash_app/providers.dart';
import 'package:cash_app/storage.dart';
import 'package:cash_app/theme.dart';
import 'package:cash_app/updates.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('the number of the published version comes from its tag', () async {
    // Widget tests answer every request with an error.
    final blocked = HttpOverrides.current;
    HttpOverrides.global = null;
    addTearDown(() => HttpOverrides.global = blocked);
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(server.close);
    var tag = 'v2.0.0-41';
    server.listen((request) => request.response
      ..headers.contentType = ContentType.json
      ..write(jsonEncode({'tag_name': tag}))
      ..close());

    expect(await fetchLatestBuild('http://localhost:${server.port}'), 41);
    tag = 'without a number';
    await expectLater(fetchLatestBuild('http://localhost:${server.port}'), throwsFormatException);
  });

  /// Shows the notice of the first tab and the card of the family tab, as version 39.
  Future<List<String>> show(WidgetTester tester, Future<int> Function() latest, {int installed = 39}) async {
    globalPrefs = await SharedPreferences.getInstance();
    final opened = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('plugins.flutter.io/url_launcher'),
        (call) async {
      opened.add(call.arguments['url']);
      return true;
    });
    await tester.pumpWidget(ProviderScope(
        key: UniqueKey(),
        overrides: [
          installedBuildProvider.overrideWithValue(installed),
          latestBuildProvider.overrideWithValue(latest),
          clockProvider.overrideWithValue(() => DateTime(2026, 3, 10, 12)),
        ],
        child: MaterialApp(
            theme: adultTheme(Brightness.light),
            home: Scaffold(body: ListView(children: const [NewVersionCard(), AndroidAppCard()])))));
    await tester.pump();
    addTearDown(() => tester.pumpWidget(const SizedBox()));
    return opened;
  }

  final notice = find.text('Hay una versión nueva de $appName');

  testWidgets('a newer version is offered until the person says no', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final opened = await show(tester, () async => 41);
    expect(notice, findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Descargar').first);
    expect(opened, ['$androidDownloads/casmy-ninos.apk']);

    await tester.tap(find.text('Ahora no'));
    await tester.pump();
    expect(notice, findsNothing);
    expect(find.textContaining('Ya está la 41.'), findsOneWidget);

    // Opened again, it is still quiet about that one, and says when there is another.
    await show(tester, () async => 41);
    expect(notice, findsNothing);
    await show(tester, () async => 42);
    expect(notice, findsOneWidget);
  });

  testWidgets('nothing is offered with the latest version, without internet or outside the published app', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await show(tester, () async => 39);
    expect(notice, findsNothing);
    expect(find.text('Versión 39'), findsOneWidget);
    expect(find.text('Es la última.'), findsOneWidget);

    await show(tester, () async => throw const SocketException('offline'));
    expect(notice, findsNothing);
    expect(find.text('No se pudo ver si hay otra más nueva.'), findsOneWidget);

    await show(tester, () async => fail('There is no need to ask'), installed: 0);
    expect(find.byType(Card), findsNothing);
  });
}
