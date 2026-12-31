import 'dart:io';

import 'package:cash_app/chores.dart';
import 'package:cash_app/home_shell.dart';
import 'package:cash_app/models.dart';
import 'package:cash_app/providers.dart';
import 'package:cash_app/storage.dart';
import 'package:cash_app/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Every tab and form opens on a small phone, with data in every list, with normal letters and with letters at
/// twice the size. It fails when a line does not fit, or a button has no name for a screen reader or is too small.
void main() {
  final user = RegisteredUser(id: '1', fullName: 'Ana Demo', email: 'ana@example.com', passwordHash: '', role: 'Usuario');

  setUpAll(() async {
    // The default test font has square letters, much wider than the real ones.
    final fonts = Directory('${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts');
    final roboto = FontLoader('Roboto');
    for (final weight in ['Regular', 'Medium', 'Bold']) {
      roboto.addFont(File('${fonts.path}/Roboto-$weight.ttf').readAsBytes().then(ByteData.sublistView));
    }
    await roboto.load();
  });

  for (final scale in [1.0, 2.0]) testWidgets('every tab and form fits and is accessible with letters at ${scale}x', (tester) async {
    final semantics = tester.ensureSemantics();
    SharedPreferences.setMockInitialValues({});
    globalPrefs = await SharedPreferences.getInstance();
    await CashStorageEngine.initializeCleanWorkspaceForNewUser(user);
    final email = user.email;
    final bank = CashStorageEngine.getAccounts(email).first.name;
    final category = CashStorageEngine.getCategories(email).firstWhere((c) => c.type == 2).name;
    await CashStorageEngine.saveTransactions(email, [
      for (final (id, who) in [('1', 'Ana Demo'), ('2', 'Luis Demo')])
        TxItem(id: 't$id', description: 'Compra de la semana en el supermercado', amount: 1234.56, type: 2,
            categoryName: category, accountName: bank, memberName: who, memberId: id, date: DateTime.now()),
    ]);
    await CashStorageEngine.saveMembers(email, [
      ...CashStorageEngine.getMembers(email),
      HouseholdMember(id: '2', name: 'Luis Demo', email: ''),
    ]);
    await CashStorageEngine.saveInstallments(email, [
      CreditInstallmentModel(id: 'i', cardName: 'Visa', description: 'Refrigeradora', totalAmount: 1200, totalMonths: 12, paidMonths: 3)
    ]);
    await CashStorageEngine.saveGoals(email,
        [SavingsGoalModel(id: 'g', title: 'Viaje', targetAmount: 5000, currentAmount: 1500, deadline: '15/07/2030')]);
    await CashStorageEngine.saveBills(email,
        [RecurringBillModel(id: 'b', title: 'Seguro', category: category, amount: 90, dueDay: 5, everyMonths: 12, dueMonth: 6),
        RecurringBillModel(id: 's', title: 'Sueldo', category: 'Sueldo', amount: 50, dueDay: 28, isIncome: true)]);

    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final container = ProviderContainer();
    container.read(authSessionProvider.notifier).state = user;
    await tester.pumpWidget(UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
            theme: adultTheme(Brightness.light),
            builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)), child: child!),
            home: const CompleteHomeShell())));

    // Collected instead of failing on the first one, so that one run shows everything there is to fix.
    final problems = <String>{};
    var place = '';
    final reportError = FlutterError.onError;
    FlutterError.onError = (details) {
      final line = RegExp(r'lib/\S+').firstMatch('$details')?.group(0);
      problems.add('$place: ${details.exceptionAsString().split('\n').first} $line');
    };

    Future<void> check() async {
      final names = await labeledTapTargetGuideline.evaluate(tester);
      for (final line in (names.reason ?? '').split('\n')) {
        // Without its position and number, a button that shows at several points of the list counts once.
        final button = line.replaceAll(RegExp(r'SemanticsNode#\d+\(Rect\.fromLTRB\([^)]*\), '), '').trim();
        if (button.isNotEmpty) problems.add('$place: $button');
      }
      // androidTapTargetGuideline measures only the part inside the list, so it fails for a button at the edge.
      final buttons = find.byWidgetPredicate((w) =>
          w is ButtonStyleButton || w is IconButton || w is PopupMenuButton || w is DropdownButton || w is ChoiceChip);
      for (final button in buttons.evaluate()) {
        final size = button.size!;
        if (size.width < 48 || size.height < 48) problems.add('$place: ${button.widget} is $size');
      }
      for (final text in tester.allRenderObjects.whereType<RenderParagraph>()) {
        // Nothing overflows when a word continues on the next line, but it is hard to read. An email may be too long.
        if (!text.text.toPlainText().contains('@') && text.softWrap && text.overflow == TextOverflow.clip && text.getMinIntrinsicWidth(double.infinity) > text.size.width + 1) {
          problems.add('$place: a word is cut in "${text.text.toPlainText()}"');
        }
      }
    }

    /// Goes down the list from the top, checking each part, until [until] is on the screen or the list ends.
    Future<bool> goDown(Finder list, [Finder? until]) async {
      final position = tester.state<ScrollableState>(
          find.descendant(of: list, matching: find.byType(Scrollable)).first).position;
      position.jumpTo(0);
      while (true) {
        await tester.pumpAndSettle();
        await check();
        if (until != null && until.hitTestable().evaluate().isNotEmpty) return true;
        if (position.pixels >= position.maxScrollExtent) return until == null;
        position.jumpTo((position.pixels + 200).clamp(0, position.maxScrollExtent));
      }
    }

    Future<void> checkForm() async {
      final sheet = find.byWidgetPredicate((w) => w is BottomSheet || w is Dialog);
      if (sheet.evaluate().isEmpty) {
        problems.add('$place does not open');
        return;
      }
      if (find.descendant(of: sheet, matching: find.byType(SingleChildScrollView)).evaluate().isNotEmpty) {
        await goDown(sheet);
      } else {
        await check();
      }
      tester.state<NavigatorState>(find.byType(Navigator).first).pop();
      await tester.pumpAndSettle();
    }

    try {
    for (final (tab, part, text, forms) in [
      (0, 0, 'Últimos movimientos', ['Factura XML', 'Registrar', 'Compra de la semana en el supermercado']),
      (1, 0, '4. Tipos de Gastos', [
        '+ Cuenta', '+ Billetera Digital', 'Traer movimientos del banco', '+ Nuevo Pago Fijo', '+ Ingreso Fijo',
        '+ Préstamo o Deuda', '+ Rubro de Gasto', '+ Rubro de Ingreso',
      ]),
      (2, 0, 'Refrigeradora', ['+ Nuevo Diferido']),
      (2, 1, 'Viaje', ['+ Nueva Meta', 'Abonar']),
      (2, 2, 'Próximos 60 días', <String>[]),
      (2, 2, 'Regla 50% Necesidades', <String>[]),
      (3, 0, 'Para quedar a mano', <String>[]),
      (4, 0, 'Tareas que dan tiempo de uso', ['Agregar hijo/a']),
      // The same tab once there is a child.
      (4, 1, 'Ordenar el cuarto', ['Nueva tarea', 'Agregar hijo/a']),
    ]) {
      place = 'Tab $tab.$part';
      container.read(navIndexProvider.notifier).state = tab;
      if (tab == 2) container.read(copilotSubTabProvider.notifier).state = part;
      if (tab == 4 && part == 1) {
        final chores = container.read(choreActionsProvider);
        await chores.addChild('Sofía');
        final sofia = container.read(childrenProvider).single;
        await chores.adjustMinutes(sofia, 95, '');
        await chores.adjustMinutes(sofia, -20, '');
        await chores.adjustMinutes(sofia, -65, 'Tiempo de uso');
        await chores.addChore([container.read(childrenProvider).single.id], 'Ordenar el cuarto', 30, ChoreRepeat.daily);
      }
      await tester.pumpAndSettle();
      // The chores tab is not a list until there is a child.
      final list = find.byType(tab == 4 && part == 0 ? SingleChildScrollView : ListView).first;
      if (!await goDown(list, find.textContaining(text))) problems.add('$place does not show "$text"');
      await goDown(list);
      for (final form in forms) {
        place = 'Tab $tab.$part';
        if (!await goDown(list, find.textContaining(form))) {
          problems.add('$place does not show "$form"');
          continue;
        }
        place = 'Form "$form"';
        await tester.tap(find.textContaining(form).hitTestable().first);
        await tester.pumpAndSettle();
        await checkForm();
      }
    }
    place = 'Movements';
    container.read(navIndexProvider.notifier).state = 0;
    await tester.pumpAndSettle();
    await goDown(find.byType(ListView).first, find.text('Buscar y ver todos'));
    await tester.tap(find.text('Buscar y ver todos'));
    await tester.pumpAndSettle();
    await goDown(find.byType(ListView).last);
    for (final filter in ['Fechas', 'Tipo', 'Categoría', 'Cuenta', 'Persona']) {
      place = 'Filter "$filter"';
      await goDown(find.byType(ListView).last, find.widgetWithText(InputChip, filter));
      await tester.tap(find.widgetWithText(InputChip, filter));
      await tester.pumpAndSettle();
      await checkForm();
    }
    place = 'Movements with filters';
    await tester.enterText(find.byType(TextField).last, 'nothing like this');
    await tester.pump(const Duration(seconds: 1));
    if (!await goDown(find.byType(ListView).last, find.text('Quitar los filtros'))) problems.add('$place: no way back');
    await tester.pageBack();
    await tester.pumpAndSettle();
    container.read(navIndexProvider.notifier).state = 4;
    await tester.pumpAndSettle();
    for (final option in ['Dar o quitar minutos', 'Límites de uso', 'Resumen semanal', 'Ver historial']) {
      place = 'Form "$option"';
      final list = find.byType(ListView).first;
      await goDown(list, find.byTooltip('Opciones de Sofía'));
      await tester.tap(find.byTooltip('Opciones de Sofía'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(option));
      await tester.pumpAndSettle();
      if (option == 'Límites de uso') {
        // Each limit shows its fields once it is on.
        for (final (limit, field) in [('Máximo por día', 'Minutos por día'), ('Solo en un horario', 'Desde'), ('Otros límites el fin de semana', 'Sin límites')]) {
          await tester.ensureVisible(find.text(limit));
          await tester.tap(find.text(limit));
          await tester.pumpAndSettle();
          if (find.textContaining(field).evaluate().isEmpty) problems.add('$place does not show "$field"');
        }
      }
      await checkForm();
    }
    } catch (error) {
      problems.add('$place: $error');
    } finally {
      FlutterError.onError = reportError;
    }
    expect(problems.join('\n'), isEmpty);
    semantics.dispose();
    await tester.pumpWidget(const SizedBox());
    container.dispose();
  });
}
