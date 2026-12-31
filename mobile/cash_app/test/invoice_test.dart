import 'dart:io';

import 'package:cash_app/invoice_view.dart';
import 'package:cash_app/models.dart';
import 'package:cash_app/providers.dart';
import 'package:cash_app/storage.dart';
import 'package:cash_app/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  final day = DateUtils.dateOnly(DateTime.now()).subtract(const Duration(days: 2));
  final written = '${day.day}/${day.month}/${day.year}';

  testWidgets('a photo fills the form, and the person checks it before saving', (tester) async {
    tester.view.physicalSize = const Size(500, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    globalPrefs = await SharedPreferences.getInstance();
    final user = RegisteredUser(id: '1', fullName: 'Ana', email: 'ana@example.com', passwordHash: '', role: 'Usuario');
    await CashStorageEngine.initializeCleanWorkspaceForNewUser(user);
    final container = ProviderContainer();
    addTearDown(container.dispose);
    container.read(authSessionProvider.notifier).state = user;

    final folder = Directory.systemTemp.createTempSync();
    addTearDown(() => folder.deleteSync(recursive: true));
    final photo = File('${folder.path}/photo.jpg');
    var text = ['Tienda Ejemplo', 'Fecha: $written', 'IVA 15%  1.18', 'TOTAL  14.38'];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(const MethodChannel('plugins.flutter.io/image_picker'), (call) async {
      expect((call.method, call.arguments['source']), ('pickImage', 1), reason: 'the gallery');
      photo.writeAsStringSync('');
      return photo.path;
    });
    messenger.setMockMethodCallHandler(const MethodChannel('text_reader'), (call) async {
      expect((call.method, call.arguments['path']), ('read', photo.path));
      return [
        for (final (i, line) in text.indexed)
          {'text': line, 'corners': [0, i * 40, 300, i * 40, 300, i * 40 + 25, 0, i * 40 + 25]},
      ];
    });

    Future<void> open() async {
      await tester.pumpWidget(UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
              theme: adultTheme(Brightness.light),
              home: Scaffold(body: Builder(builder: (context) => TextButton(onPressed: () => openInvoice(context), child: const Text('Open')))))));
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
    }

    Finder field(String label) => find.widgetWithText(TextField, label);
    String value(String label) => tester.widget<TextField>(field(label)).controller!.text;

    await open();
    await tester.tap(find.text('Elegir foto'));
    await tester.pumpAndSettle();
    expect((value('Comercio'), value('Total (USD)')), ('Tienda Ejemplo', '14.38'));
    expect(find.text('Incluye \$1.18 de IVA.'), findsOneWidget);
    expect(find.textContaining('Compara estos datos'), findsOneWidget);
    expect(photo.existsSync(), isFalse, reason: 'the copy is not kept');

    // Another category than the first one, to see it again with the next invoice from this shop.
    final category = container.read(categoriesProvider).lastWhere((c) => c.type == 2).name;
    await tester.tap(find.byType(DropdownButtonFormField<String>).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text(category).last);
    await tester.pumpAndSettle();
    await tester.enterText(field('Total (USD)'), '14,83');
    await tester.tap(find.text('Guardar factura'));
    await tester.pumpAndSettle();
    final saved = container.read(transactionsListProvider).single;
    expect((saved.description, saved.amount, saved.categoryName), ('Tienda Ejemplo (IVA: \$1.18)', 14.83, category));
    expect(DateUtils.isSameDay(saved.date, day), isTrue);

    text = ['Tienda Ejemplo', 'Fecha: $written', 'TOTAL  14.83'];
    await open();
    await tester.tap(find.text('Elegir foto'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Ya anotaste un gasto de ese monto ese día'), findsOneWidget);
    expect(find.text(category), findsOneWidget);

    // A photo without a total keeps what there was.
    text = ['?'];
    await tester.tap(find.text('Elegir foto'));
    await tester.pumpAndSettle();
    expect(find.textContaining('No encontramos el total'), findsOneWidget);
    expect(value('Comercio'), 'Tienda Ejemplo');

    await tester.enterText(field('También puedes pegar el XML aquí'),
        '<factura><razonSocial>Otra Tienda</razonSocial><importeTotal>9.20</importeTotal></factura>');
    await tester.pump();
    expect((value('Comercio'), value('Total (USD)')), ('Otra Tienda', '9.20'));
  });
}
