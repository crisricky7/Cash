import 'dart:typed_data';

import 'package:cash_app/bank_statement.dart';
import 'package:cash_app/models.dart';
import 'package:cash_app/files.dart';
import 'package:cash_app/month_report.dart';
import 'package:cash_app/providers.dart';
import 'package:cash_app/spreadsheet.dart';
import 'package:cash_app/storage.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('what is written can be read, whatever the text has', () {
    final (sheets, :from1904) = readSpreadsheet(writeSpreadsheet({
      'Hoja & más': [
        ['Fecha', 'Texto', 'Monto'],
        [DateTime(2026, 12, 24, 23, 59), 'Ñandú "A&B" <1>, 😀\n=1+1', 1234.5],
        [DateTime(2024, 2, 29), 'Sin el signo\u0001', 0.1 + 0.2],
      ],
      'Otra': [['Una sola celda']],
    }))!;
    expect(from1904, isFalse);
    expect(sheets, [
      [
        ['Fecha', 'Texto', 'Monto'],
        ['46380', 'Ñandú "A&B" <1>, 😀\n=1+1', '1234.500000'],
        ['45351', 'Sin el signo', '0.300000'],
      ],
      [['Una sola celda']],
    ]);
  });

  testWidgets('the movements of a month go to an Excel file', (tester) async {
    TxItem tx(String id, int type, DateTime date, {String? to}) => TxItem(
        id: id, description: 'Movimiento $id', amount: 12.5, type: type, date: date, //
        categoryName: type == 3 ? 'Transferencia' : 'Sueldo / Ingreso Principal', accountName: 'Efectivo Disponible',
        destinationAccountName: to, memberName: 'Ana Demo');
    final user = RegisteredUser(id: '1', fullName: 'Ana Demo', email: 'ana@example.com', passwordHash: '', role: 'Usuario');
    SharedPreferences.setMockInitialValues({});
    globalPrefs = await SharedPreferences.getInstance();
    await CashStorageEngine.initializeCleanWorkspaceForNewUser(user);
    await CashStorageEngine.saveTransactions(user.email, [
      tx('1', 1, DateTime(2026, 12, 24, 18)), tx('2', 2, DateTime(2026, 12, 23, 9)), //
      tx('3', 3, DateTime(2026, 12, 1), to: 'Visa'), tx('4', 2, DateTime(2026, 11, 30)),
    ]);
    late String savedAs;
    late Uint8List saved;
    final container = ProviderContainer(overrides: [
      clockProvider.overrideWithValue(() => DateTime(2026, 12, 24, 20)),
      saveFileProvider.overrideWithValue((button, name, bytes, mimeType) async {
        savedAs = name;
        saved = bytes;
        return true;
      }),
    ]);
    addTearDown(container.dispose);
    container.read(authSessionProvider.notifier).state = user;
    tester.view.physicalSize = const Size(900, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: Scaffold(body: SingleChildScrollView(child: MonthReportView())))));
    await tester.tap(find.text('Guardar diciembre en Excel'));
    await tester.pumpAndSettle();

    expect(savedAs, 'casmy-movimientos-2026-12-24.xlsx');
    final (sheets, from1904: _) = readSpreadsheet(saved)!;
    expect(sheets.single, [
      ['Fecha', 'Tipo', 'Categoría', 'Descripción', 'Cuenta', 'Cuenta destino', 'Persona', 'Monto (USD)'],
      ['46380', 'Ingreso', 'Sueldo / Ingreso Principal', 'Movimiento 1', 'Efectivo Disponible', '', 'Ana Demo', '12.500000'],
      ['46379', 'Gasto', 'Sueldo / Ingreso Principal', 'Movimiento 2', 'Efectivo Disponible', '', 'Ana Demo', '12.500000'],
      ['46357', 'Transferencia', '', 'Movimiento 3', 'Efectivo Disponible', 'Visa', 'Ana Demo', '12.500000'],
    ]);
    // The app itself reads it as a statement.
    expect(BankStatement.read(saved).rows.map((r) => (r.date.day, r.amount)).take(2), [(24, 12.5), (23, -12.5)]);
  });
}
