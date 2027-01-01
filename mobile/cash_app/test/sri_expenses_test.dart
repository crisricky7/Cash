import 'dart:convert';
import 'dart:typed_data';

import 'package:cash_app/backup.dart';
import 'package:cash_app/files.dart';
import 'package:cash_app/household_actions.dart';
import 'package:cash_app/models.dart';
import 'package:cash_app/providers.dart';
import 'package:cash_app/spreadsheet.dart';
import 'package:cash_app/sri_expenses.dart';
import 'package:cash_app/sri_expenses_view.dart';
import 'package:cash_app/storage.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _food = 'Supermercado y Alimentación', _bills = 'Servicios Básicos (Luz/Agua/Internet)';
const _schoolAndHealth = 'Educación y Salud', _leisure = 'Restaurantes, Salidas y Ocio';

TxItem _spent(String text, double amount,
        {String category = _food, DateTime? date, String member = 'Ana Demo', String? memberId}) =>
    TxItem(
        id: '$text $amount $date', description: text, amount: amount, type: 2, categoryName: category,
        accountName: 'Efectivo Disponible', memberName: member, memberId: memberId, date: date ?? DateTime(2026, 12, 24));

void main() {
  final user = RegisteredUser(id: '1', fullName: 'Ana Demo', email: 'ana@example.com', passwordHash: '', role: 'Usuario');

  Future<ProviderContainer> device(List<TxItem> expenses, {List<Override> overrides = const []}) async {
    SharedPreferences.setMockInitialValues({});
    globalPrefs = await SharedPreferences.getInstance();
    await CashStorageEngine.initializeCleanWorkspaceForNewUser(user);
    await CashStorageEngine.saveTransactions(user.email, expenses);
    final container = ProviderContainer(
        overrides: [clockProvider.overrideWithValue(() => DateTime(2027, 1, 15)), ...overrides]);
    addTearDown(container.dispose);
    container.read(authSessionProvider.notifier).state = user;
    return container;
  }

  test('an expense goes to the type that its words say, or else its category', () {
    for (final (type, category, texts) in [
      (SriType.food, _food, ['SUPERMAXI 12', 'Arroz', _food]),
      (SriType.food, _leisure, ['UBER *EATS', 'Almuerzo', 'Cafés']),
      (SriType.health, _schoolAndHealth, ['FYBECA 120', 'Consulta Dra. Demo', 'Veterinaria']),
      (SriType.education, _schoolAndHealth, ['Colegio', 'Bus escolar', 'Útiles y uniformes']),
      (SriType.education, _leisure, ['Cine']),
      (SriType.housing, _bills, ['CNEL EP PLANILLA', 'PAGO LUZ', 'Gas']),
      (SriType.housing, 'Casa', ['Arriendo']),
      (SriType.housing, 'Arriendo', ['Enero']),
      (SriType.clothing, _food, ['Zapatos']),
      (SriType.tourism, _leisure, ['Hotel en la playa']),
      (SriType.none, 'Transporte y Combustible', ['Taxi al hospital', 'Peaje', 'Llanta']),
      (SriType.none, _bills, ['Claro', 'NETFLIX.COM']),
      // The SRI accepts the internet only if it is for studying, and a category with two types does not say which one.
      (SriType.unclear, _bills, ['Internet', 'NETLIFE', _bills]),
      (SriType.unclear, _schoolAndHealth, ['Mensualidad', _schoolAndHealth]),
      (SriType.unclear, _leisure, ['La Esquina', _leisure]),
      // A bank does not say what was bought, and the category of an unknown text is only a guess.
      (SriType.unclear, _food, ['TRANSFERENCIA A LUIS', 'RETIRO CAJERO', 'Seguro del carro']),
      (SriType.none, _food, ['COMISION TRANSFERENCIA', 'INTERESES SOBREGIRO']),
      (SriType.unclear, 'Mascotas', ['Varios']),
    ]) {
      for (final text in texts) {
        expect(const SriSettings().typeOf(_spent(text, 1, category: category)), type, reason: '$text, in $category');
      }
    }
  });

  test('the limit depends on the year and on the dependants', () {
    String limit(int year, {int dependents = 0, bool hasDisability = false}) =>
        SriSettings(dependents: dependents, hasDisability: hasDisability).limit(year).toStringAsFixed(2);
    // The ones of the official form: https://www.primicias.ec/economia/tabla-decuento-gastos-personales-impuesto-renta-canastas-basicas-sri-115251/
    expect([for (var n = 0; n <= 5; n++) limit(2026, dependents: n)],
        ['5752.60', '7396.20', '9039.80', '11505.20', '13970.60', '16436.00']);
    expect(limit(2026, dependents: 1, hasDisability: true), '82180.00');
    expect(limit(2025), '5588.17');
    expect(limit(2027), limit(2026), reason: 'the basket of 2027 is not known yet');

    for (final (dependents, rebate) in [(0, '1035.47'), (5, '2958.48')]) {
      final summary = SriSummary(2026, [_spent('Arriendo', 30000)], SriSettings(dependents: dependents));
      expect([summary.rebate.least, summary.rebate.most].map((r) => r.toStringAsFixed(2)), [rebate, rebate]);
    }
  });

  test('without VAT there is a range, except for an invoice that says how much it was', () {
    SriSummary of(List<TxItem> expenses) => SriSummary(2026, expenses, const SriSettings());
    String range(({double least, double most}) r) => '${r.least.toStringAsFixed(2)}-${r.most.toStringAsFixed(2)}';
    final summary = of([_spent('Arroz', 115), _spent(r'Fybeca (IVA: $15.00)', 115), _spent('Taxi', 50)]);
    expect((summary.paid(), range(summary.withoutVat())), (230, '200.00-215.00'));
    expect(range(summary.withoutVat(SriType.health)), '100.00-100.00');
    expect(range(summary.rebate), '36.00-38.70');
    expect(of([]).paid(), 0);
  });

  test('only the months that ended can lack expenses', () {
    final expenses = [for (final month in [3, 3, 11]) _spent('Arroz', 1, date: DateTime(2026, month, 2))];
    expect(emptyMonths(expenses, 2026, DateTime(2027, 1, 15)), 10);
    expect(emptyMonths(expenses, 2026, DateTime(2026, 11, 30)), 9);
    expect(emptyMonths([], 2027, DateTime(2027, 1, 15)), 0);
    expect([for (final month in [1, 3, 4, 12]) sriYearOf(DateTime(2027, month))], [2026, 2026, 2027, 2027]);
  });

  test('a choice counts for the expenses with the same name, stays on the device and goes in a backup', () async {
    final container = await device([]);
    final notifier = container.read(sriSettingsProvider.notifier);
    notifier.change(container.read(sriSettingsProvider).copyWith(
        dependents: 2, texts: {'mensualidad': SriType.health}, categories: {'Mascotas': SriType.food}));
    notifier.change(container.read(sriSettingsProvider).copyWith(texts: {'la esquina': SriType.none}));

    void check(SriSettings settings) {
      expect((settings.dependents, settings.hasDisability), (2, false));
      expect([
        for (final (text, category) in [
          ('MENSUALIDAD 12', _schoolAndHealth), ('La Esquina', _leisure), ('Otra Esquina', _leisure), //
          ('Collar', 'Mascotas'), ('Veterinaria', 'Mascotas')
        ])
          settings.typeOf(_spent(text, 1, category: category))
      ], [SriType.health, SriType.none, SriType.unclear, SriType.food, SriType.health]);
    }

    check(SriSettings.of(SriSettings.saved(user.email)));
    final copy = Backup.parse(Backup.of(user.email, DateTime(2027)).text);
    final other = await device([]);
    expect(other.read(sriSettingsProvider).dependents, 0);
    await other.read(householdActionsProvider).restore(copy);
    check(other.read(sriSettingsProvider));

    // Something from a later version does not spoil the rest.
    final later = SriSettings.of([...copy.sri, {'text': 'consulta', 'type': 'new'}, {'dependents': 'new'}, 3]);
    expect(later.toJson(), copy.sri);
    // A copy of an earlier version has nothing about this.
    final old = jsonDecode(copy.text) as Map<String, dynamic>;
    (old['data'] as Map).remove('sri');
    await other.read(householdActionsProvider).restore(Backup.parse(jsonEncode(old)));
    expect(other.read(sriSettingsProvider).dependents, 0);
  });

  testWidgets('the page adds up a year, and a correction moves the expenses with that name', (tester) async {
    late String savedAs;
    late Uint8List saved;
    final container = (await tester.runAsync(() => device([
          _spent('Arriendo', 400, category: 'Casa', date: DateTime(2026, 11, 2)),
          _spent('La Esquina', 30, category: _leisure),
          _spent('La Esquina', 20, category: _leisure, date: DateTime(2026, 12, 20)),
          _spent('El Rincón', 50, category: _leisure),
          _spent('Taxi', 5),
          _spent('Colegio', 90, member: 'Luis Demo'),
          _spent('Otro año', 999, date: DateTime(2027, 1, 2)),
          _spent('Otro año', 1, date: DateTime(2027, 1, 3), member: 'Luis Demo'),
        ], overrides: [
          saveFileProvider.overrideWithValue((button, name, bytes, mimeType) async {
            savedAs = name;
            saved = bytes;
            return true;
          }),
        ])))!;
    tester.view.physicalSize = const Size(600, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(UncontrolledProviderScope(container: container, child: const MaterialApp(home: SriExpensesView())));
    await tester.pumpAndSettle();
    Future<void> tap(Finder finder) async {
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    expect(find.text(r'Llevas $490.00 de un tope de $5,752.60'), findsOneWidget);
    expect(find.text('Hay 10 meses de 2026 sin gastos anotados. Puedes traerlos de tu banco.'), findsOneWidget);

    await tap(find.text('Falta elegir el tipo'));
    expect(find.text('2 gastos, el último el 24/12/2026'), findsOneWidget);
    await tap(find.text('La Esquina'));
    expect(find.text('El Rincón'), findsNWidgets(2), reason: 'the question says which others there are');
    await tap(find.text('También los demás de "$_leisure"'));
    await tap(find.widgetWithText(ListTile, 'Alimentación').last);
    expect(find.text(r'Llevas $590.00 de un tope de $5,752.60'), findsOneWidget);
    expect(find.text('Falta elegir el tipo'), findsNothing);

    await tap(find.text('Ninguna'));
    await tap(find.text('3').last);
    expect(find.text(r'Llevas $590.00 de un tope de $11,505.20'), findsOneWidget);

    await tap(find.text('Guardar en Excel'));
    expect(savedAs, 'casmy-gastos-personales-2026.xlsx');
    final (sheets, from1904: _) = readSpreadsheet(saved)!;
    expect(sheets.first.take(2), [
      ['Tipo de gasto', 'Pagado (USD)', 'Sin IVA, al menos (USD)', 'Sin IVA, hasta (USD)'],
      ['Vivienda', '400', '347.830000', '400'],
    ]);
    expect(sheets.first.skip(7), [
      ['Total', '590', '513.040000', '590'],
      ['Tope de 2026', '', '11505.200000', '11505.200000'],
      ['Rebaja estimada', '', '92.350000', '106.200000'],
    ]);
    expect([for (final row in sheets.last) '${row[0]}, ${row[2]}, ${row[5]}, ${row[6]}'], [
      'Tipo de gasto, Descripción, Persona, Pagado (USD)',
      'Vivienda, Arriendo, Ana Demo, 400',
      'Educación, arte y cultura, Colegio, Luis Demo, 90',
      'Alimentación, La Esquina, Ana Demo, 20',
      'Alimentación, La Esquina, Ana Demo, 30',
      'Alimentación, El Rincón, Ana Demo, 50',
      'No cuenta, Taxi, Ana Demo, 5',
    ]);

    // Each person files their own.
    await tap(find.text('Todo el hogar'));
    await tap(find.text('Luis Demo').last);
    expect(find.text(r'Llevas $90.00 de un tope de $11,505.20'), findsOneWidget);

    await tap(find.byTooltip('Año siguiente'));
    expect(find.text('2027'), findsOneWidget);
    expect(find.text('Todo el hogar'), findsOneWidget);
    expect(find.text(r'Llevas $1,000.00 de un tope de $11,505.20'), findsOneWidget);
    expect(find.textContaining('Es el tope de 2026.'), findsOneWidget);
    expect(find.textContaining('sin gastos anotados'), findsNothing);
  });

  testWidgets('two people with the same name are apart, and what changes while the page is open counts', (tester) async {
    final container = (await tester.runAsync(() => device([
          _spent('Arroz', 10, memberId: user.id),
          _spent('Arroz', 20, memberId: '2'),
          // Ana copied this from a device, and it is Luis who paid.
          _spent('Arroz', 40, memberId: user.id, member: 'Luis Demo'),
        ])))!;
    await tester.pumpWidget(UncontrolledProviderScope(container: container, child: const MaterialApp(home: SriExpensesView())));
    await tester.pumpAndSettle();
    expect(find.textContaining(r'Llevas $70.00'), findsOneWidget);
    await tester.tap(find.text('Todo el hogar'));
    await tester.pumpAndSettle();
    expect((find.text('Ana Demo').evaluate().length, find.text('Luis Demo').evaluate().length), (2, 1));
    await tester.tap(find.text('Ana Demo').last);
    await tester.pumpAndSettle();
    expect(find.textContaining(r'Llevas $20.00'), findsOneWidget);

    final actions = container.read(householdActionsProvider);
    await tester.runAsync(() => actions.addMovement(_spent('Pan', 5, memberId: '2')));
    await tester.pumpAndSettle();
    expect(find.textContaining(r'Llevas $25.00'), findsOneWidget);
    await tester.runAsync(() async {
      for (final t in container.read(transactionsListProvider).where((t) => t.memberId == '2')) {
        await actions.deleteMovement(t);
      }
    });
    await tester.pumpAndSettle();
    expect((find.textContaining(r'Llevas $50.00').evaluate().length, find.text('Todo el hogar').evaluate().length), (1, 1));
  });
}
