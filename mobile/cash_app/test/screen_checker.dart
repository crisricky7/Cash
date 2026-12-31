import 'dart:io';

import 'package:cash_app/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// Visits screens on a small phone, with normal letters and with letters at twice the size. It fails when a line does
/// not fit, or a button has no name for a screen reader or is too small.
void testScreens(String description, Future<void> Function(ScreenChecker screens) visit) {
  setUpAll(_loadFont);
  for (final scale in [1.0, 2.0]) {
    testWidgets('$description, with letters at ${scale}x', (tester) async {
      final semantics = tester.ensureSemantics();
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final screens = ScreenChecker._(tester, scale);
      final reportError = FlutterError.onError;
      FlutterError.onError = (details) {
        final line = RegExp(r'lib/\S+').firstMatch('$details')?.group(0);
        screens.report('${details.exceptionAsString().split('\n').first} $line');
      };
      try {
        await visit(screens);
      } catch (error) {
        screens.report('$error');
      } finally {
        FlutterError.onError = reportError;
      }
      expect(screens._problems.join('\n'), isEmpty);
      semantics.dispose();
      await tester.pumpWidget(const SizedBox());
      screens._container?.dispose();
    });
  }
}

Future<void>? _font;

/// The default test font has square letters, much wider than the real ones.
Future<void> _loadFont() => _font ??= () async {
      final fonts = Directory('${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts');
      final roboto = FontLoader('Roboto');
      for (final weight in ['Regular', 'Medium', 'Bold']) {
        final bytes = File('${fonts.path}/Roboto-$weight.ttf').readAsBytesSync();
        roboto.addFont(Future.value(ByteData.sublistView(bytes)));
      }
      await roboto.load();
    }();

class ScreenChecker {
  final WidgetTester tester;
  final double _scale;
  ScreenChecker._(this.tester, this._scale);

  /// Collected instead of failing on the first one, so that one run shows everything there is to fix.
  final _problems = <String>{};

  ProviderContainer? _container;

  /// Goes before each problem.
  var place = '';
  void report(String problem) => _problems.add('$place: $problem');

  Future<void> show(Widget screen, {required ProviderContainer container, ThemeData? theme}) async {
    _container = container;
    await tester.pumpWidget(UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
            theme: theme ?? adultTheme(Brightness.light),
            builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(_scale)), child: child!),
            home: screen)));
    await tester.pumpAndSettle();
  }

  Future<void> check() async {
    final names = await labeledTapTargetGuideline.evaluate(tester);
    for (final line in (names.reason ?? '').split('\n')) {
      // Without its position and number, a button that shows at several points of the list counts once.
      final button = line.replaceAll(RegExp(r'SemanticsNode#\d+\(Rect\.fromLTRB\([^)]*\), '), '').trim();
      if (button.isNotEmpty) report(button);
    }
    // androidTapTargetGuideline measures only the part inside the list, so it fails for a button at the edge.
    final buttons = find.byWidgetPredicate((w) =>
        w is ButtonStyleButton || w is IconButton || w is PopupMenuButton || w is DropdownButton || w is ChoiceChip);
    for (final button in buttons.evaluate()) {
      final size = button.size!;
      if (size.width < 48 || size.height < 48) report('${button.widget} is $size');
    }
    for (final text in tester.allRenderObjects.whereType<RenderParagraph>()) {
      // Nothing overflows when a word continues on the next line, but it is hard to read. An email or an address may be too long.
      final words = text.text.toPlainText();
      if (!words.contains(RegExp('@|://')) &&
          text.softWrap &&
          text.overflow == TextOverflow.clip &&
          text.getMinIntrinsicWidth(double.infinity) > text.size.width + 1) {
        report('a word is cut in "$words"');
      }
    }
  }

  /// Goes down the list from the top, checking each part, until [until] is on the screen or the list ends.
  Future<bool> goDown(Finder list, [Finder? until]) async {
    final position =
        tester.state<ScrollableState>(find.descendant(of: list, matching: find.byType(Scrollable)).first).position;
    position.jumpTo(0);
    while (true) {
      await tester.pumpAndSettle();
      await check();
      if (until != null && until.hitTestable().evaluate().isNotEmpty) return true;
      if (position.pixels >= position.maxScrollExtent) return until == null;
      position.jumpTo((position.pixels + 200).clamp(0, position.maxScrollExtent));
    }
  }

  /// Checks the form or question that is open, and closes it.
  Future<void> checkForm() async {
    final sheet = find.byWidgetPredicate((w) => w is BottomSheet || w is Dialog);
    if (sheet.evaluate().isEmpty) return report('it does not open');
    Future<void> visit() =>
        find.descendant(of: sheet, matching: find.byType(SingleChildScrollView)).evaluate().isEmpty
            ? check()
            : goDown(sheet);
    await visit();
    if (find.descendant(of: sheet, matching: find.byType(TextField)).evaluate().isNotEmpty) {
      final where = place;
      place = '$where, with the keyboard';
      tester.view.viewInsets = const FakeViewPadding(bottom: 260);
      await visit();
      tester.view.resetViewInsets();
      place = where;
    }
    tester.state<NavigatorState>(find.byType(Navigator).first).pop();
    await tester.pumpAndSettle();
  }

  /// Goes to [button] in [list] and presses it.
  Future<bool> press(Finder list, Finder button) async {
    if (!await goDown(list, button)) {
      report('there is no $button');
      return false;
    }
    await tester.tap(button.hitTestable().first);
    await tester.pumpAndSettle();
    return true;
  }
}
