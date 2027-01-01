import 'package:cash_app/account_dialogs.dart';
import 'package:cash_app/auth_screen.dart';
import 'package:cash_app/chores.dart';
import 'package:cash_app/chores_view.dart';
import 'package:cash_app/device_lock_view.dart';
import 'package:cash_app/home_shell.dart';
import 'package:cash_app/language.dart';
import 'package:cash_app/models.dart';
import 'package:cash_app/pantry.dart';
import 'package:cash_app/providers.dart';
import 'package:cash_app/sri_expenses.dart';
import 'package:cash_app/storage.dart';
import 'package:cash_app/theme.dart';
import 'package:cash_app/updates.dart';
import 'package:cash_app/upkeep.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'screen_checker.dart';

const _email = 'ana@example.com';

/// An account with nothing in it, open.
Future<ProviderContainer> _account({List<Override> overrides = const []}) async {
  SharedPreferences.setMockInitialValues({});
  globalPrefs = await SharedPreferences.getInstance();
  final user = RegisteredUser(id: '1', fullName: 'Ana Demo', email: _email, passwordHash: '', role: 'Usuario');
  await CashStorageEngine.initializeCleanWorkspaceForNewUser(user);
  final container = ProviderContainer(overrides: overrides);
  container.read(authSessionProvider.notifier).state = user;
  return container;
}

Future<void> _addChores(ChoreActions actions, ProviderContainer container) async {
  await actions.addChild('Sofía');
  final sofia = container.read(childrenProvider).single;
  await actions.adjustMinutes(sofia, 95, '');
  await actions.adjustMinutes(sofia, -20, '');
  await actions.adjustMinutes(sofia, -65, 'Tiempo de uso');
  await actions.addChore([sofia.id], 'Pasear al perro', 30, ChoreRepeat.daily);
}

void main() {
  testScreens('every tab and form', (screens) async {
    final tester = screens.tester;
    final container = await _account();
    final bank = CashStorageEngine.getAccounts(_email).first.name;
    final category = CashStorageEngine.getCategories(_email).firstWhere((c) => c.type == 2).name;
    await CashStorageEngine.saveAccounts(_email, [
      ...CashStorageEngine.getAccounts(_email),
      AccountModel(id: 'l1', name: 'Mariana Demo', type: AccountModel.loanType, balance: 1250.5, dueDate: DateTime(2020, 9, 30)),
      AccountModel(id: 'l2', name: 'Luis Demo', type: AccountModel.loanType, balance: -80, dueDate: DateTime(2090, 9, 30)),
      AccountModel(id: 'l3', name: 'Carla Demo', type: AccountModel.loanType, balance: 0),
      AccountModel(id: 'c1', name: 'Visa Demo', type: AccountModel.cardType, balance: -1345.6, dueDate: DateTime(2020, 9, 15)),
      AccountModel(id: 'c2', name: 'Diners Demo', type: AccountModel.cardType, balance: 1500),
    ]);
    await CashStorageEngine.saveTransactions(_email, [
      for (final (id, who) in [('1', 'Ana Demo'), ('2', 'Luis Demo')])
        TxItem(id: 't$id', description: 'Compra de la semana en el supermercado', amount: 1234.56, type: 2,
            categoryName: category, accountName: bank, memberName: who, memberId: id, date: DateTime.now()),
      TxItem(id: 't3', description: 'Taxi', amount: 4, type: 2, categoryName: category, accountName: bank,
          memberName: 'Ana Demo', memberId: '1', date: DateTime.now().subtract(const Duration(days: 345))),
      // One that does not count for the SRI, and two that do not say their type.
      for (final name in ['Uber', 'Netlife', 'Booking'])
        TxItem(id: name, description: name, amount: 1234.56, type: 2, categoryName: category, accountName: bank,
            memberName: 'Luis Demo', memberId: '2', date: DateTime(sriYearOf(DateTime.now()), 3)),
    ]);
    await CashStorageEngine.saveMembers(_email, [
      ...CashStorageEngine.getMembers(_email),
      HouseholdMember(id: '2', name: 'Luis Demo', email: ''),
    ]);
    await CashStorageEngine.saveInstallments(_email, [
      CreditInstallmentModel(id: 'i', cardName: 'Visa', description: 'Refrigeradora', totalAmount: 1200, totalMonths: 12, paidMonths: 3)
    ]);
    await CashStorageEngine.saveGoals(_email,
        [SavingsGoalModel(id: 'g', title: 'Viaje', targetAmount: 5000, currentAmount: 1500, deadline: '15/07/2030')]);
    await CashStorageEngine.saveBills(_email, [
      RecurringBillModel(id: 'b', title: 'Seguro', category: category, amount: 90, dueDay: 5, everyMonths: 12, dueMonth: 6),
      RecurringBillModel(id: 's', title: 'Sueldo', category: 'Sueldo', amount: 50, dueDay: 28, isIncome: true),
    ]);
    await LocalUpkeep(_email).save([
      for (final (title, kind, due, done) in [
        ('Biblioteca de la escuela', UpkeepKind.maintenance, DateTime(2020, 5, 30), DateTime(2019, 11, 30)),
        ('Ordenar el cuarto', UpkeepKind.expiry, DateTime.now(), null),
        ('Poner la mesa y lavar los platos después de cenar', UpkeepKind.expiry, DateTime(2060, 12, 30), null),
        ('Pasear al perro', UpkeepKind.maintenance, null, DateTime(2020, 5, 30)),
      ])
        UpkeepItem(title, title, kind, dueDate: due, everyMonths: 24, noticeDays: 30, note: 'Demo', lastDoneOn: done),
    ]);
    await screens.show(const CompleteHomeShell(), container: container);

    for (final (tab, part, text, forms) in [
      (0, 0, 'Guarda una copia de tus datos', <String>[]),
      (0, 0, 'Últimos movimientos', ['Factura', 'Registrar', 'Compra de la semana en el supermercado']),
      (1, 0, '4. Tipos de Gastos', [
        '+ Cuenta', '+ Billetera Digital', 'Traer movimientos del banco', '+ Nuevo Pago Fijo', '+ Ingreso Fijo',
        '+ Préstamo o Deuda', 'Me pagó', '+ Rubro de Gasto', '+ Rubro de Ingreso',
      ]),
      (2, 0, 'Refrigeradora', ['+ Nuevo Diferido']),
      (2, 1, 'Viaje', ['+ Nueva Meta', 'Abonar']),
      (2, 2, 'Próximos', <String>[]),
      (2, 2, 'Regla 50% Necesidades', <String>[]),
      (3, 0, 'Todavía no se puede: ', <String>[]),
      (3, 0, 'Para quedar a mano', ['Mi código de recuperación', 'Eliminar mi cuenta']),
      (4, 0, 'Tareas que dan tiempo de uso', ['Agregar hijo/a']),
      // The same tab once there is a child.
      (4, 1, 'Pasear al perro', ['Nueva tarea', 'Ideas de tareas', 'Agregar hijo/a']),
    ]) {
      screens.place = 'Tab $tab.$part';
      container.read(navIndexProvider.notifier).state = tab;
      if (tab == 2) container.read(copilotSubTabProvider.notifier).state = part;
      if (tab == 4 && part == 1) await _addChores(container.read(choreActionsProvider), container);
      await tester.pumpAndSettle();
      // The chores tab is not a list until there is a child.
      final list = find.byType(tab == 4 && part == 0 ? SingleChildScrollView : ListView).first;
      if (!await screens.goDown(list, find.textContaining(shown(text)))) screens.report('it does not show "$text"');
      await screens.goDown(list);
      for (final form in forms) {
        screens.place = 'Tab $tab.$part, "$form"';
        if (await screens.press(list, find.textContaining(shown(form)))) await screens.checkForm();
      }
    }

    container.read(navIndexProvider.notifier).state = 1;
    await tester.pumpAndSettle();
    final wallets = find.byType(ListView).first;
    screens.place = 'Paying a card';
    if (await screens.press(wallets, find.widgetWithText(FilledButton, shown('Pagar')))) await screens.checkForm();
    screens.place = 'Editing a card';
    if (await screens.press(wallets, find.byTooltip(shown('Opciones')))) {
      await tester.tap(find.text(shown('Editar')).last);
      await tester.pumpAndSettle();
      await screens.checkForm();
    }
    screens.place = 'A bank statement';
    if (await screens.press(wallets, find.text(shown('Traer movimientos del banco')))) {
      await tester.enterText(find.byType(TextField).last,
          'Fecha;Detalle;Valor\n24/12/2026;Compra de la semana en el supermercado;1234.56\n23/12/2026;Taxi;4');
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text(shown('Revisar')));
      await tester.tap(find.text(shown('Revisar')));
      await tester.pumpAndSettle();
      await screens.checkForm();
    }

    container.read(navIndexProvider.notifier).state = 2;
    container.read(copilotSubTabProvider.notifier).state = 2;
    await tester.pumpAndSettle();
    screens.place = 'Expenses for the SRI';
    await screens.press(find.byType(ListView).first, find.text(shown('Gastos personales para el SRI')));
    final expenses = find.byType(ListView).last;
    for (final type in SriType.values) {
      await screens.press(expenses, find.text(type.label));
    }
    await screens.goDown(expenses);
    screens.place = 'The type of an expense';
    if (await screens.press(expenses, find.text('Netlife'))) await screens.checkForm();
    await tester.pageBack();
    await tester.pumpAndSettle();

    container.read(navIndexProvider.notifier).state = 0;
    await tester.pumpAndSettle();
    screens.place = 'An empty pantry';
    await screens.press(find.byType(ListView).first, find.text(shown('Despensa')));
    await screens.goDown(find.byType(ListView).last);
    final now = DateTime.now();
    await LocalPantry(_email).save([
      for (final (i, level) in [(0, PantryLevel.out), (1, PantryLevel.low), (2, PantryLevel.enough)])
        PantryItem('$i', 'Compra de la semana en el supermercado', level: level),
      for (final days in [-3, -1, 0, 1, 5, 90])
        PantryItem('d$days', 'Sofía', expiresOn: DateTime(now.year, now.month, now.day + days)),
    ]);
    container.invalidate(pantryProvider);
    screens.place = 'The pantry';
    await screens.goDown(find.byType(ListView).last);
    screens.place = 'How much is left';
    await screens.press(find.byType(ListView).last, find.byTooltip(tr('Cuánto queda de {}', ['Sofía'])));
    await screens.check();
    await tester.tap(find.text(shown('Queda poco')).last);
    await tester.pumpAndSettle();
    screens.place = 'A product of the pantry';
    if (await screens.press(find.byType(ListView).last, find.text('Sofía'))) await screens.checkForm();
    await tester.pageBack();
    await tester.pumpAndSettle();
    screens.place = 'Maintenance and expiry dates';
    await screens.press(find.byType(ListView).first, find.text(shown('Mantenimiento y vencimientos')));
    final upkeep = find.byType(ListView).last;
    for (final form in ['Agregar', 'Ya se hizo', 'Renovar']) {
      screens.place = 'Maintenance and expiry dates, "$form"';
      if (form == 'Agregar') {
        await tester.tap(find.text(tr('Agregar')));
        await tester.pumpAndSettle();
        // Sent empty, it says what is missing.
        await tester.ensureVisible(find.text(tr('Guardar')));
        await tester.tap(find.text(tr('Guardar')));
        await tester.pumpAndSettle();
      } else {
        await screens.press(upkeep, find.text(tr(form)));
        await tester.ensureVisible(find.byType(TextField));
        await tester.enterText(find.byType(TextField), '1234.56');
        await tester.pumpAndSettle();
      }
      await screens.checkForm();
    }
    screens.place = 'Ideas of maintenance and expiry dates';
    for (final ideas in ['Ideas de mantenimiento', 'Ideas de vencimientos']) {
      await screens.press(upkeep, find.text(shown(ideas)));
    }
    await screens.goDown(upkeep);
    await tester.pageBack();
    await tester.pumpAndSettle();

    screens.place = 'Movements';
    await screens.press(find.byType(ListView).first, find.text(shown('Buscar y ver todos')));
    await screens.goDown(find.byType(ListView).last);
    for (final filter in ['Fechas', 'Tipo', 'Categoría', 'Cuenta', 'Persona']) {
      screens.place = 'Filter "$filter"';
      await screens.press(find.byType(ListView).last, find.widgetWithText(InputChip, shown(filter)));
      await screens.checkForm();
    }
    screens.place = 'Movements with filters';
    await tester.enterText(find.byType(TextField).last, 'nothing like this');
    await tester.pump(const Duration(seconds: 1));
    if (!await screens.goDown(find.byType(ListView).last, find.text(shown('Quitar los filtros')))) screens.report('no way back');
    await tester.pageBack();
    await tester.pumpAndSettle();

    for (final (tab, name, options) in [
      (1, 'Mariana Demo', ['Corregir', 'Dar por saldado']),
      (3, 'Luis Demo', ['Quitar del hogar']),
      (4, 'Sofía', ['Dar o quitar minutos', 'Límites de uso', 'Resumen semanal', 'Ver historial', 'Vincular su dispositivo']),
    ]) {
      container.read(navIndexProvider.notifier).state = tab;
      await tester.pumpAndSettle();
      for (final option in options) {
        screens.place = 'Option "$option"';
        if (!await screens.press(find.byType(ListView).first, find.byTooltip(tr('Opciones de {}', [name])))) continue;
        await screens.check();
        await tester.tap(find.text(shown(option)));
        await tester.pumpAndSettle();
        if (option == 'Límites de uso') {
          // Each limit shows its fields once it is on.
          for (final (limit, field) in [
            ('Máximo por día', 'Minutos por día'),
            ('Solo en un horario', 'Desde'),
            ('Otros límites el fin de semana', 'Sin límites'),
          ]) {
            await tester.ensureVisible(find.text(shown(limit)));
            await tester.tap(find.text(shown(limit)));
            await tester.pumpAndSettle();
            if (find.textContaining(shown(field)).evaluate().isEmpty) screens.report('it does not show "$field"');
          }
        }
        await screens.checkForm();
      }
    }
  });

  testScreens('signing in', (screens) async {
    SharedPreferences.setMockInitialValues({});
    globalPrefs = await SharedPreferences.getInstance();
    await screens.show(const RealAuthScreen(), container: ProviderContainer());
    final page = find.byType(SingleChildScrollView).first;
    for (final (mode, button) in [
      ('Iniciar Sesión', 'Iniciar Sesión'),
      ('¿Olvidaste tu contraseña?', 'Cambiar contraseña'),
      ('Crear Cuenta', 'Crear cuenta'),
    ]) {
      screens.place = '"$mode"';
      await screens.press(page, find.text(shown(mode)));
      await screens.goDown(page);
      // Sent empty, it says what is missing.
      await screens.press(page, find.widgetWithText(FilledButton, shown(button)));
      await screens.goDown(page);
    }
  });

  testScreens('a child\'s device', (screens) async {
    final tester = screens.tester;
    var lock = {'configured': false, 'permission': false, 'allowed': <String>[]};
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('cash/device_lock'),
        (call) async => switch (call.method) {
              'status' => lock,
              'apps' => [for (final name in ['Biblioteca de la escuela', 'Mapas']) {'id': name, 'name': name}],
              'checkPin' => call.arguments['pin'] == '2468' ? null : 'Demasiados intentos. Espera 12 min.',
              _ => null,
            });
    final container = await _account(overrides: [
      installedBuildProvider.overrideWithValue(39),
      latestBuildProvider.overrideWithValue(() async => 40),
    ]);
    final actions = container.read(choreActionsProvider);
    await _addChores(actions, container);
    final sofia = container.read(childrenProvider).single;
    await actions.adjustMinutes(sofia, 200, '');
    for (final chore in ['Poner la mesa y lavar los platos después de cenar', 'Leer', 'Pasear al perro']) {
      await actions.addChore([sofia.id], chore, 15, ChoreRepeat.once);
    }
    final device = ChildDevice(sofia.id, 'Sofía', email: _email);
    await screens.show(ChildHome(device: device), container: container, theme: kidsTheme(Brightness.light));
    final page = find.byType(Scrollable).first;
    Future<void> visit(String place) async {
      screens.place = place;
      await screens.goDown(find.ancestor(of: page, matching: find.byType(RefreshIndicator)).evaluate().isEmpty
          ? find.byType(ListView).first
          : find.byType(RefreshIndicator).first);
    }

    await visit('Chores');
    await screens.press(find.byType(ListView).first, find.text(shown('Ya la hice')));
    await visit('A chore that waits');
    await screens.press(find.byType(ListView).first, find.text(shown('Usar mi tiempo')));
    await visit('Using the time');
    await screens.press(find.byType(ListView).first, find.textContaining(shown('Parar')));

    Future<void> openMenu(String option) async {
      await tester.tap(find.byTooltip(shown('Para la persona adulta')));
      await tester.pumpAndSettle();
      await screens.check();
      await tester.tap(find.text(shown(option)));
      await tester.pumpAndSettle();
    }

    screens.place = 'Going back to the account';
    await openMenu('Volver a la cuenta de la persona adulta');
    await screens.checkForm();

    screens.place = 'The lock, off';
    await openMenu('Bloqueo del dispositivo');
    await screens.goDown(find.byType(ListView).last);
    screens.place = 'A new PIN';
    await screens.press(find.byType(ListView).last, find.text(shown('Aceptar y crear un PIN')));
    await screens.checkForm();
    await tester.pageBack();
    await tester.pumpAndSettle();

    for (final permission in [false, true]) {
      screens.place = 'The lock, on, ${permission ? 'with' : 'without'} its permission';
      lock = {'configured': true, 'permission': permission, 'allowed': ['Mapas']};
      await openMenu('Bloqueo del dispositivo');
      await tester.enterText(find.byType(TextField), '0000');
      await tester.tap(find.text(shown('Continuar')));
      await tester.pumpAndSettle();
      await screens.check();
      await tester.enterText(find.byType(TextField), '2468');
      await tester.tap(find.text(shown('Continuar')));
      await tester.pumpAndSettle();
      await screens.goDown(find.byType(ListView).last);
      await tester.pageBack();
      await tester.pumpAndSettle();
    }
  });

  testScreens('questions and notices', (screens) async {
    final container = await _account(overrides: [
      installedBuildProvider.overrideWithValue(39),
      latestBuildProvider.overrideWithValue(() async => 40),
    ]);
    late BuildContext context;
    await screens.show(Scaffold(body: Builder(builder: (page) {
      context = page;
      return ListView(children: [
        const NewVersionCard(),
        const AndroidAppCard(),
        LockDownload(shown('Para bloquear las demás apps en un Android')),
      ]);
    })), container: container);
    screens.place = 'Notices';
    await screens.goDown(find.byType(ListView));
    for (final (name, open) in <(String, Future<void> Function())>[
      ('A question', () => confirmAction(context, title: tr('Quitar del hogar'), message: shown('Dejará de ver este hogar.'), action: tr('Quitar del hogar'))),
      ('A password', () => askPassword(context, title: tr('Hacer titular a {}', ['Luis Demo']), message: shown('Dejará de ver este hogar.'), button: tr('Hacer titular'), action: (_) async {})),
      ('A recovery code', () => showRecoveryCode(context, 'ABCD-EFGH-JKMN-PQRS')),
      ('A recovery code for someone', () => showRecoveryCode(context, 'ABCD-EFGH-JKMN-PQRS', forPerson: 'Luis Demo')),
      ('A PIN', () => askPin(context)),
    ]) {
      screens.place = name;
      open();
      await screens.tester.pumpAndSettle();
      await screens.checkForm();
    }
  });
}
