import 'dart:io';
import 'dart:typed_data';

import 'package:cash_app/bank_import.dart';
import 'package:cash_app/common_widgets.dart';
import 'package:cash_app/models.dart';
import 'package:cash_app/providers.dart';
import 'package:cash_app/storage.dart';
import 'package:file_selector_platform_interface/file_selector_platform_interface.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _OneFile extends FileSelectorPlatform {
  final Uint8List bytes;
  _OneFile(this.bytes);

  @override
  Future<XFile?> openFile(
          {List<XTypeGroup>? acceptedTypeGroups, String? initialDirectory, String? confirmButtonText}) async =>
      XFile.fromData(bytes);
}

void main() {
  final user = RegisteredUser(id: '1', fullName: 'Ana Demo', email: 'ana@example.com', passwordHash: '', role: 'Usuario');
  late ProviderContainer container;
  late String bank;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    globalPrefs = await SharedPreferences.getInstance();
    await CashStorageEngine.initializeCleanWorkspaceForNewUser(user);
    final accounts = CashStorageEngine.getAccounts(user.email);
    bank = accounts.first.name;
    await CashStorageEngine.saveAccounts(user.email,
        [...accounts, AccountModel(id: 'v', name: 'Visa', type: AccountModel.cardType, balance: -10, dueDate: DateTime(2026, 12, 20))]);
    container = ProviderContainer(overrides: [clockProvider.overrideWithValue(() => DateTime(2026, 12, 24, 20))]);
    container.read(authSessionProvider.notifier).state = user;
  });

  Future<void> open(WidgetTester tester, {String? account}) async {
    tester.view.physicalSize = const Size(900, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    addTearDown(container.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
            home: Scaffold(
                body: Builder(
                    builder: (context) => TextButton(
                        onPressed: () => showAdaptiveSheetOrDialog(context: context, child: const BankImportForm()),
                        child: const Text('Abrir')))))));
    await tester.tap(find.text('Abrir'));
    await tester.pumpAndSettle();
    if (account != null) {
      await tester.tap(find.byType(DropdownButtonFormField<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.text(account).last);
      await tester.pumpAndSettle();
    }
  }

  Future<void> paste(WidgetTester tester, String text) async {
    await tester.enterText(find.byType(TextField), text);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Revisar'));
    await tester.pumpAndSettle();
  }

  double balance(String name) => container.read(accountsProvider).firstWhere((a) => a.name == name).balance;
  Map<String, double> saved() => {
        for (final t in container.read(transactionsListProvider)) t.description: t.type == 1 ? t.amount : -t.amount
      };

  testWidgets('the Excel file of the bank', (tester) async {
    FileSelectorPlatform.instance = _OneFile(File('test/files/apache_poi.xls').readAsBytesSync());
    await open(tester);
    await tester.tap(find.text('Elegir el archivo'));
    await tester.pumpAndSettle();
    expect(find.text('3 en el archivo'), findsOneWidget);
    // The file has a column that says it.
    expect(find.text('Cambiar gastos por ingresos'), findsNothing);
    await tester.tap(find.text('Guardar 3'));
    await tester.pumpAndSettle();
    expect(saved(), {'PAGO LUZ ÑANDÚ': -41.2, 'SUELDO': 1100, 'Farmacia “Cruz” & hijos': -12.5});
    expect(balance(bank), 1058.8);
  });

  testWidgets('in a card, purchases are expenses, the payment is a transfer and the balance is what is owed', (tester) async {
    await open(tester, account: 'Visa');
    await paste(tester, 'Fecha;Detalle;Valor;Saldo\n24/12/2026;Cine;20;70\n23/12/2026;Farmacia;12;50\n22/12/2026;PAGO;-30;38');
    expect(find.text(r'-$20.00'), findsOneWidget);
    expect(find.text(r'+$30.00'), findsOneWidget);
    expect(find.text('Vino de $bank'), findsOneWidget);
    expect(find.text('Lo que debes hoy según el banco (USD)'), findsOneWidget);
    expect(find.text('70.00'), findsOneWidget);
    await tester.tap(find.text('Guardar 3'));
    await tester.pumpAndSettle();
    final movements = container.read(transactionsListProvider);
    expect(movements.map((t) => (t.description, t.type, t.accountName, t.destinationAccountName)),
        [('Cine', 2, 'Visa', null), ('Farmacia', 2, 'Visa', null), ('PAGO', 3, bank, 'Visa')]);
    expect((balance('Visa'), balance(bank)), (-70, -30));
    expect(container.read(accountsProvider).last.dueDate, DateTime(2027, 1, 20));

    // The bank tells the same payment, which is already recorded.
    await tester.tap(find.text('Abrir'));
    await tester.pumpAndSettle();
    await paste(tester, 'Fecha;Detalle;Valor\n23/12/2026;TARJETA VISA;-30');
    expect(find.textContaining('Parece ya anotado'), findsOneWidget);
    expect(find.text('Guardar'), findsOneWidget);
  });

  testWidgets('money between two accounts of the household is a transfer, and the next time it is known', (tester) async {
    await open(tester);
    await paste(tester, 'Fecha;Detalle;Valor\n24/12/2026;RECARGA 001;-15\n23/12/2026;Cine;-20');
    await tester.tap(find.byType(DropdownButton<String>).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pasó a Efectivo Disponible').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Guardar 2'));
    await tester.pumpAndSettle();
    expect((balance(bank), balance('Efectivo Disponible')), (-35, 15));
    expect(container.read(monthsProvider).last.expense, 20);

    await tester.tap(find.text('Abrir'));
    await tester.pumpAndSettle();
    await paste(tester, 'Fecha;Detalle;Valor\n24/12/2026;RECARGA 002;-40');
    expect(find.text('Pasó a Efectivo Disponible'), findsOneWidget);
  });

  testWidgets('a category goes also to the next rows with the same text', (tester) async {
    await open(tester);
    await paste(tester,
        'Fecha;Detalle;Valor\n24/12/2026;TIENDA 1;-1\n23/12/2026;TIENDA 2;-2\n22/12/2026;PANADERIA;-3\n21/12/2026;TIENDA 3;-4\n20/12/2026;TIENDA 4;5');
    Future<void> choose(int row, String option) async {
      await tester.tap(find.byType(DropdownButton<String>).at(row));
      await tester.pumpAndSettle();
      await tester.tap(find.text(option).last);
      await tester.pumpAndSettle();
    }

    // One chosen by hand stays.
    await choose(3, 'Pasó a Efectivo Disponible');
    await choose(1, 'Transporte y Combustible');
    await choose(0, 'Educación y Salud');
    await tester.tap(find.text('Guardar 5'));
    await tester.pumpAndSettle();
    expect({for (final t in container.read(transactionsListProvider)) t.description: t.categoryName}, {
      'TIENDA 1': 'Educación y Salud',
      'TIENDA 2': 'Transporte y Combustible',
      'PANADERIA': 'Supermercado y Alimentación',
      'TIENDA 3': 'Transferencia',
      'TIENDA 4': 'Sueldo / Ingreso Principal',
    });

    await tester.tap(find.text('Abrir'));
    await tester.pumpAndSettle();
    await paste(tester, 'Fecha;Detalle;Valor\n14/12/2026;KIOSCO 1;-1\n13/12/2026;KIOSCO 2;-2\n12/12/2026;KIOSCO 3;3');
    await choose(0, 'Educación y Salud');
    expect(find.text('Educación y Salud'), findsNWidgets(2));
  });

  testWidgets('a row that becomes income is compared again with what is recorded and with the fixed income', (tester) async {
    await CashStorageEngine.saveBills(user.email, [
      RecurringBillModel(
          id: 's', title: 'Sueldo', category: 'Sueldo / Ingreso Principal', amount: 50, dueDay: 30, isIncome: true)
    ]);
    await open(tester);
    Future<void> asIncome(int row) async {
      await tester.tap(find.byType(DropdownButton<String>).at(row));
      await tester.pumpAndSettle();
      await tester.tap(find.text('No es un gasto, es un ingreso').last);
      await tester.pumpAndSettle();
    }

    const text = 'Fecha;Detalle;Valor\n24/12/2026;Cine;20\n23/12/2026;SUELDO;50';
    await paste(tester, text);
    expect(find.text('Es tu ingreso fijo: Sueldo'), findsNothing);
    await asIncome(1);
    expect(tester.widget<FilterChip>(find.byType(FilterChip)).selected, true);
    await tester.tap(find.text('Guardar 2'));
    await tester.pumpAndSettle();
    expect(container.read(recurringBillsProvider).single.isPaidIn(DateTime(2026, 12)), true);

    // Both are recorded now, and the file still calls the salary an expense.
    await tester.tap(find.text('Abrir'));
    await tester.pumpAndSettle();
    await paste(tester, text);
    expect(find.text('Guardar 1'), findsOneWidget);
    await asIncome(0);
    expect(find.textContaining('Parece ya anotado'), findsNWidgets(2));
    expect(find.text('Guardar'), findsOneWidget);
  });

  testWidgets('what the file does not say can be changed, all at once or one by one', (tester) async {
    await open(tester);
    await paste(tester, 'Fecha;Detalle;Valor\n24/12/2026;Cine;20\n23/12/2026;Sueldo;50');
    expect(find.textContaining('quedó como gasto'), findsOneWidget);
    expect(find.text(r'-$20.00'), findsOneWidget);
    await tester.tap(find.text('Cambiar gastos por ingresos'));
    await tester.pumpAndSettle();
    expect(find.textContaining('quedó como gasto'), findsNothing);
    expect(find.text(r'+$20.00'), findsOneWidget);
    expect(find.text(r'+$50.00'), findsOneWidget);

    await tester.tap(find.byType(DropdownButton<String>).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('No es un ingreso, es un gasto').last);
    await tester.pumpAndSettle();
    expect(find.text(r'-$20.00'), findsOneWidget);
    expect(find.text(r'+$50.00'), findsOneWidget);
    await tester.tap(find.text('Guardar 2'));
    await tester.pumpAndSettle();
    expect(saved(), {'Cine': -20, 'Sueldo': 50});
    expect(balance(bank), 30);
  });
}
