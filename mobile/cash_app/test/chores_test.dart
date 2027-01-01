import 'dart:async';

import 'package:cash_app/chores.dart';
import 'package:cash_app/chores_view.dart';
import 'package:cash_app/main.dart';
import 'package:cash_app/models.dart';
import 'package:cash_app/providers.dart';
import 'package:cash_app/storage.dart';
import 'package:cash_app/api_client.dart';
import 'package:cash_app/device_lock.dart';
import 'package:cash_app/device_lock_view.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _email = 'alex@example.com';

/// Answers once and accepts changes, but later reads can fail.
class _ChildApi extends ApiClient {
  bool answers = true;
  bool stopped = false;
  _ChildApi() : super(baseUrl: '');
  @override
  Future<dynamic> get(String path) async => answers
      ? {'id': '1', 'name': 'Emma', 'balanceMinutes': 10, 'secondsLeft': 599, 'hasLinkedDevice': true, 'chores': [], 'requests': [], 'history': []}
      : throw const CashActionException('No connection', noConnection: true);
  @override
  Future<dynamic> post(String path, Map<String, dynamic> body) async => stopped = path.endsWith('stop');
}

/// Saves each chore only when the test says so.
class _SlowChores extends LocalChoreActions {
  final gate = Completer<void>();
  _SlowChores(super.ref);
  @override
  Future<void> addChore(List<String> childIds, String title, int minutes, ChoreRepeat repeat, {int days = everyDay}) async {
    await gate.future;
    await super.addChore(childIds, title, minutes, repeat, days: days);
  }
}

void main() {
  // A Wednesday.
  late DateTime now;
  late LocalChores store;
  ChildProfile child() => store.profiles().single;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    globalPrefs = await SharedPreferences.getInstance();
    now = DateTime(2026, 1, 7, 15);
    store = LocalChores(_email, clock: () => now);
    await store.addChild('Emma');
  });

  Future<Chore> addChore(int minutes, ChoreRepeat repeat) async {
    await store.addChore([child().id], 'Ordenar', minutes, repeat);
    return child().chores.last;
  }

  final fails = throwsA(isA<CashActionException>());

  test('minutes count once, after an adult approves', () async {
    final chore = await addChore(30, ChoreRepeat.daily);
    await store.complete(chore.id, byChild: true);
    expect((child().balanceMinutes, child().chores.single.status), (0, ChoreStatus.pending));
    await expectLater(store.complete(chore.id, byChild: true), fails);

    final request = child().requests.single;
    await store.review(request.id, approve: true);
    await expectLater(store.review(request.id, approve: true), fails);
    expect((child().balanceMinutes, child().chores.single.status), (30, ChoreStatus.approved));
  });

  test('a rejected chore can be done again', () async {
    final chore = await addChore(20, ChoreRepeat.once);
    await store.complete(chore.id, byChild: true);
    await store.review(child().requests.single.id, approve: false);
    expect(child().chores.single.status, ChoreStatus.rejected);
    await store.complete(chore.id, byChild: false);
    expect((child().balanceMinutes, child().chores.single.status), (20, ChoreStatus.approved));
  });

  test('chores start again each day or each Monday, and a single one leaves the list', () async {
    for (final repeat in ChoreRepeat.values) {
      await store.complete((await addChore(5, repeat)).id, byChild: false);
    }
    List<(ChoreRepeat, bool)> shown() =>
        [for (final c in child().chores) (c.repeat, c.canBeDone)];

    now = DateTime(2026, 1, 11, 23);
    expect(shown(), [(ChoreRepeat.daily, true), (ChoreRepeat.weekly, false)]);
    now = DateTime(2026, 1, 12);
    expect(shown(), [(ChoreRepeat.daily, true), (ChoreRepeat.weekly, true)]);
    expect(child().balanceMinutes, 15);
  });

  test('using time spends started minutes and never more than there are', () async {
    final id = child().id;
    await expectLater(store.startTimer(id), fails);
    await store.adjust(id, 30, '');
    await expectLater(store.adjust(id, -31, ''), fails);

    await store.startTimer(id);
    now = now.add(const Duration(minutes: 10, seconds: 1));
    expect(child().available(now), const Duration(minutes: 19, seconds: 59));
    await store.stopTimer(id);
    expect(child().balanceMinutes, 19);

    await store.startTimer(id);
    now = now.add(const Duration(hours: 3));
    expect((child().balanceMinutes, child().isUsingTime(now)), (0, false));
    await store.adjust(id, 5, 'Premio');
    expect((child().balanceMinutes, child().timerEndsAt), (5, null));
  });

  test('a daily chore is only done on its days', () async {
    final id = child().id;
    // Mondays and Thursdays. Today is Wednesday.
    await store.addChore([id], 'Sacar la basura', 10, ChoreRepeat.daily, days: 9);
    final chore = child().chores.single;
    expect((chore.repeatLabel, chore.canBeDone, chore.isForToday), ('Lun, Jue', false, false));
    await expectLater(store.complete(chore.id, byChild: true), fails);
    now = DateTime(2026, 1, 8, 9);
    expect(child().chores.single.canBeDone, isTrue);
    await store.complete(chore.id, byChild: true);

    await store.updateChore(chore.id, 'Sacar la basura', 10, ChoreRepeat.daily, days: 31);
    expect(child().chores.single.repeatLabel, 'Lunes a viernes');
    await store.updateChore(chore.id, 'Sacar la basura', 10, ChoreRepeat.weekly, days: 1);
    expect((child().chores.single.days, child().chores.single.repeatLabel), (everyDay, 'Cada semana'));
  });

  testWidgets('an adult chooses chores from a list, and only the ones a child does not have', (tester) async {
    tester.view.physicalSize = const Size(500, 2000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await store.addChore([child().id], 'poner la mesa', 5, ChoreRepeat.daily);
    final container = ProviderContainer();
    container.read(authSessionProvider.notifier).state =
        RegisteredUser(id: '1', fullName: 'Alex', email: _email, role: 'Titular', passwordHash: '');
    await tester.pumpWidget(UncontrolledProviderScope(
        container: container, child: const MaterialApp(home: Scaffold(body: ChoresView()))));
    await tester.pumpAndSettle();
    expect(find.text('Elegir de una lista'), findsNothing);

    await tester.runAsync(() => container.read(choreActionsProvider).addChild('Leo'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Elegir de una lista'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Agregar tareas'));
    await tester.pumpAndSettle();
    expect(find.text('Elige al menos una tarea.'), findsOneWidget);

    Finder idea(String title) => find.widgetWithText(CheckboxListTile, title);
    await tester.tap(idea('Poner la mesa'));
    await tester.tap(idea('Hacer los deberes'));
    await tester.pump();
    // Emma has the first one already, so only Leo gets it.
    await tester.tap(find.widgetWithText(FilterChip, 'Emma'));
    await tester.pump();
    await tester.tap(find.text('Agregar tareas'));
    await tester.pumpAndSettle();
    expect(find.byType(ChoreIdeasForm), findsNothing);
    List<(String, int, String)> choresOf(String name) => [
          for (final c in container.read(childrenProvider).firstWhere((c) => c.name == name).chores)
            (c.title, c.minutes, c.repeatLabel)
        ];
    expect(choresOf('Emma'), [('poner la mesa', 5, 'Cada día'), ('Hacer los deberes', 20, 'Lunes a viernes')]);
    expect(choresOf('Leo'), [('Poner la mesa', 5, 'Cada día'), ('Hacer los deberes', 20, 'Lunes a viernes')]);

    await tester.tap(find.text('Ideas de tareas'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilterChip, 'Emma'));
    await tester.pump();
    expect(idea('Poner la mesa'), findsNothing);
    expect(idea('Leer un rato'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    container.dispose();
  });

  testWidgets('all the chosen chores are saved when the list closes before', (tester) async {
    tester.view.physicalSize = const Size(500, 2000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    late final _SlowChores slow;
    final container = ProviderContainer(overrides: [choreActionsProvider.overrideWith((ref) => slow = _SlowChores(ref))]);
    container.read(authSessionProvider.notifier).state =
        RegisteredUser(id: '1', fullName: 'Alex', email: _email, role: 'Titular', passwordHash: '');
    await tester.pumpWidget(UncontrolledProviderScope(
        container: container, child: const MaterialApp(home: Scaffold(body: ChoresView()))));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ideas de tareas'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Poner la mesa'));
    await tester.tap(find.text('Leer un rato'));
    await tester.pump();
    await tester.tap(find.text('Agregar tareas'));
    await tester.pump();
    await tester.tapAt(const Offset(250, 5));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(ChoreIdeasForm), findsNothing);
    slow.gate.complete();
    await tester.pumpAndSettle();
    expect(container.read(childrenProvider).single.chores.map((c) => c.title), ['Poner la mesa', 'Leer un rato']);
    await tester.pumpWidget(const SizedBox());
    container.dispose();
  });

  test('the weekend can have other limits', () async {
    final id = child().id;
    await store.adjust(id, 100, '');
    await store.setLimits(id, const UseLimits(dailyMinutes: 30, weekend: UseLimits(from: 600, to: 1200)));
    expect(child().limits.label, 'Lunes a viernes: hasta 30 min por día\nFin de semana: de 10:00 a 20:00');
    await store.startTimer(id);
    expect(child().available(now), const Duration(minutes: 30));
    now = DateTime(2026, 1, 10, 9);
    await expectLater(store.startTimer(id), fails);
    now = DateTime(2026, 1, 10, 19);
    await store.startTimer(id);
    expect(child().available(now), const Duration(minutes: 60));
    expect(store.forServer().single['weekend'], {'dailyLimitMinutes': null, 'allowedFromMinute': 600, 'allowedToMinute': 1200, 'weekend': null});

    expect(const UseLimits(weekend: UseLimits()).isEmpty, isTrue);
    // Sunday night does not go on into Monday, which has other limits. Saturday does go on into Sunday.
    const free = UseLimits(from: 900, to: 1200, weekend: UseLimits());
    expect(free.endFrom(DateTime(2026, 1, 11, 23, 50), 60, 0), DateTime(2026, 1, 12));
    expect(free.endFrom(DateTime(2026, 1, 10, 23, 50), 60, 0), DateTime(2026, 1, 11, 0, 50));
    expect(const UseLimits(dailyMinutes: 60).endFrom(DateTime(2026, 1, 11, 23, 50), 60, 0), DateTime(2026, 1, 12, 0, 50));
    // Friday night in the household is already Saturday in UTC.
    const limits = UseLimits(dailyMinutes: 10, weekend: UseLimits(dailyMinutes: 20), utcOffsetMinutes: -300);
    expect(limits.endFrom(DateTime.utc(2026, 1, 10, 2), 60, 0), DateTime.utc(2026, 1, 10, 2, 10));
  });

  test('a daily limit keeps the other minutes for another day', () async {
    final id = child().id;
    await store.adjust(id, 100, '');
    await store.setLimits(id, const UseLimits(dailyMinutes: 30));
    await store.startTimer(id);
    now = now.add(const Duration(minutes: 9, seconds: 30));
    expect(child().stopped(now).balanceMinutes, 90);
    await store.stopTimer(id);
    await store.startTimer(id);
    expect(child().available(now), const Duration(minutes: 20));
    now = now.add(const Duration(hours: 1));
    expect((child().balanceMinutes, child().usedTodayMinutes, child().isUsingTime(now)), (70, 30, false));
    await expectLater(store.startTimer(id), fails);

    now = now.add(const Duration(days: 1));
    await store.startTimer(id);
    now = now.add(const Duration(minutes: 5));
    await store.setLimits(id, const UseLimits(dailyMinutes: 2));
    expect((child().balanceMinutes, child().timerEndsAt), (65, null), reason: 'a lower limit also stops the timer');
    await store.setLimits(id, const UseLimits());
    await store.startTimer(id);
    expect(child().available(now), const Duration(minutes: 65));
  });

  test('minutes are only used in the allowed hours', () async {
    final id = child().id;
    await store.adjust(id, 100, '');
    await store.setLimits(id, const UseLimits(from: 16 * 60, to: 20 * 60));
    await expectLater(store.startTimer(id), fails);
    now = DateTime(2026, 1, 7, 19, 30, 30);
    await store.startTimer(id);
    expect(child().available(now), const Duration(minutes: 29, seconds: 30));
    now = DateTime(2026, 1, 7, 20);
    expect((child().balanceMinutes, child().timerEndsAt), (70, null));
    await expectLater(store.startTimer(id), fails);
    expect(store.forServer().single['allowedToMinute'], 1200);

    await store.setLimits(id, const UseLimits());
    await store.startTimer(id);
    now = now.add(const Duration(minutes: 40));
    await store.setLimits(id, const UseLimits(from: 20 * 60 + 30, to: 21 * 60));
    expect((child().balanceMinutes, child().available(now)), (30, const Duration(minutes: 20)),
        reason: 'the present is inside the new hours');
  });

  test('each week adds up chores and minutes', () async {
    final id = child().id;
    now = DateTime(2026, 1, 4, 20);
    await store.adjust(id, 15, '');
    now = DateTime(2026, 1, 5, 8);
    await store.complete((await addChore(30, ChoreRepeat.daily)).id, byChild: false);
    await store.complete((await addChore(10, ChoreRepeat.once)).id, byChild: true);
    await store.adjust(id, -5, '');
    await store.startTimer(id);
    now = DateTime(2026, 1, 11, 23);

    final weeks = store.weeks(id);
    expect(weeks.length, 4);
    final monday = weeks.first.days.first;
    expect(weeks.first.start, DateTime(2026, 1, 5));
    expect((monday.choresDone, monday.earned, monday.used, monday.removed), (1, 30, 40, 5));
    expect(weeks.first.days.skip(1).every((d) => d.isEmpty), isTrue);
    expect((weeks[1].total.earned, weeks[1].days.last.earned), (15, 15));

    await store.adjust(id, 60, '');
    await store.startTimer(id);
    now = now.add(const Duration(minutes: 20));
    expect(store.weeks(id).first.days.last.used, 20, reason: 'the timer is still running');
    expect(child().isUsingTime(now), isTrue);
  });

  testWidgets('an adult adds a child with the key of the keyboard', (tester) async {
    await tester.pumpWidget(ProviderScope(overrides: [
      authSessionProvider.overrideWith((ref) => RegisteredUser(id: '1', fullName: 'Alex', email: _email, role: 'Titular', passwordHash: '')),
    ], child: const MaterialApp(home: Scaffold(body: ChoresView()))));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Agregar hijo/a'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'emma');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.text('Ya hay un perfil con ese nombre.'), findsOneWidget);

    await tester.enterText(find.byType(TextField), '👧🏽 Sofía');
    // A touch outside only closes the keyboard.
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();
    await tester.showKeyboard(find.byType(TextField));
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.text('👧🏽'), findsOneWidget);
    expect(LocalChores(_email).profiles().map((c) => c.name), ['Emma', '👧🏽 Sofía']);

    await tester.tap(find.byTooltip('Opciones de Emma'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Vincular su dispositivo'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Todavía no se puede'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('an adult reads the weeks of a child', (tester) async {
    final real = LocalChores(_email);
    await real.adjust(real.profiles().single.id, 90, '');
    await tester.pumpWidget(ProviderScope(overrides: [
      authSessionProvider.overrideWith((ref) => RegisteredUser(id: '1', fullName: 'Alex', email: _email, role: 'Titular', passwordHash: '')),
    ], child: const MaterialApp(home: Scaffold(body: ChoresView()))));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Opciones de Emma'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Resumen semanal'));
    await tester.pumpAndSettle();
    expect(find.text('ganó 1 h 30 min'), findsOneWidget);
    await tester.tap(find.byTooltip('Semana anterior'));
    await tester.pumpAndSettle();
    expect(find.text('No hizo tareas ni usó minutos.'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('an adult sets a daily limit, and the child sees when it is used', (tester) async {
    final real = LocalChores(_email);
    final id = real.profiles().single.id;
    await real.adjust(id, 90, '');
    await tester.pumpWidget(ProviderScope(overrides: [
      authSessionProvider.overrideWith((ref) => RegisteredUser(id: '1', fullName: 'Alex', email: _email, role: 'Titular', passwordHash: '')),
    ], child: const MaterialApp(home: Scaffold(body: ChoresView()))));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Opciones de Emma'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Límites de uso'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Máximo por día'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Minutos por día'), '20');
    await tester.tap(find.text('Guardar límites'));
    await tester.pumpAndSettle();
    expect(find.text('Hasta 20 min por día'), findsOneWidget);
    await tester.tap(find.byTooltip('Opciones de Emma'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Límites de uso'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Otros límites el fin de semana'));
    await tester.pumpAndSettle();
    expect(find.text('Sin límites el sábado y el domingo.'), findsOneWidget);
    await tester.ensureVisible(find.text('Guardar límites'));
    await tester.tap(find.text('Guardar límites'));
    await tester.pumpAndSettle();
    expect(find.text('Lunes a viernes: hasta 20 min por día\nFin de semana: sin límites'), findsOneWidget);
    await real.setLimits(id, const UseLimits(dailyMinutes: 20));

    final device = ChildDevice(id, 'Emma', email: _email);
    Future<void> open() async {
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(ProviderScope(child: MaterialApp(home: ChildHome(device: device))));
      await tester.pump();
    }

    await open();
    expect(find.text('Ahora puedes usar hasta 20 min.'), findsOneWidget);
    final past = LocalChores(_email, clock: () => DateTime.now().subtract(const Duration(seconds: 1)));
    await past.startTimer(id);
    await real.stopTimer(id);
    await real.setLimits(id, const UseLimits(dailyMinutes: 1));
    await open();
    expect(find.textContaining('El límite de hoy es de 1 min y ya se usó.'), findsOneWidget);
    expect(find.text('Usar mi tiempo'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

  test('a shared household uses its own hours, not those of the device', () {
    const limits = UseLimits(from: 15 * 60, to: 20 * 60, utcOffsetMinutes: -300);
    expect(limits.whyNot(DateTime.utc(2026, 1, 7, 21), 0), isNull);
    expect(limits.whyNot(DateTime.utc(2026, 1, 7, 16), 0), isNotNull);
    expect(limits.endFrom(DateTime.utc(2026, 1, 8, 0, 30), 90, 0), DateTime.utc(2026, 1, 8, 1));
  });

  test('labels', () {
    expect([0, 45, 60, 95].map(minutesLabel), ['0 min', '45 min', '1 h', '1 h 35 min']);
    expect(countdownLabel(const Duration(seconds: 65)), '01:05');
    expect(countdownLabel(const Duration(hours: 1, seconds: 1)), '1:00:01');
  });

  testWidgets('a parent creates a chore, hands over the device, and approves', (tester) async {
    tester.view.physicalSize = const Size(500, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    late final RegisteredUser user;
    await tester.runAsync(() async {
      user = RegisteredUser(id: '1', fullName: 'Alex', email: _email, role: 'Titular', passwordHash: await PasswordHasher.hash('demo-pass'));
      await CashStorageEngine.saveRegisteredUsers([user]);
      await LocalChores(_email).deleteChild(child().id);
    });
    await tester.pumpWidget(const ProviderScope(child: CashApp()));
    final container = ProviderScope.containerOf(tester.element(find.byType(CashApp)));
    container.read(authSessionProvider.notifier).state = user;
    await tester.pump();
    await tester.tap(find.text('Tareas'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Agregar hijo/a'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Emma');
    await tester.tap(find.text('Guardar'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Nueva tarea'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Tarea'), 'Leer');
    await tester.enterText(find.widgetWithText(TextField, 'Minutos que gana'), '25');
    for (var i = 0; i < 7; i++) {
      await tester.tap(find.byTooltip(weekdayNames[i]));
    }
    await tester.tap(find.text('Guardar tarea'));
    await tester.pumpAndSettle();
    expect(find.text('Elige al menos un día.'), findsOneWidget);
    for (var i = 0; i < 7; i++) {
      await tester.tap(find.byTooltip(weekdayNames[i]));
    }
    await tester.tap(find.text('Guardar tarea'));
    await tester.pumpAndSettle();
    expect(find.text('25 min • Cada día'), findsOneWidget);

    await tester.tap(find.byTooltip('Opciones de Emma'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pasarle este dispositivo'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continuar'));
    await tester.pumpAndSettle();
    expect(find.byType(ChildHome), findsOneWidget);
    expect(ChildDevice.load()?.name, 'Emma', reason: 'closing the app must not open the account');
    await tester.tap(find.text('Ya la hice'));
    await tester.pumpAndSettle();
    expect(find.text('Esperando que la aprueben'), findsOneWidget);

    Future<void> leaveWith(String password) async {
      await tester.enterText(find.byType(TextField), password);
      await tester.runAsync(() async {
        await tester.tap(find.widgetWithText(FilledButton, 'Volver'));
        await Future<void>.delayed(const Duration(seconds: 3));
      });
      await tester.pumpAndSettle();
    }

    await tester.tap(find.byTooltip('Para la persona adulta'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Volver a la cuenta de la persona adulta'));
    await tester.pumpAndSettle();
    await leaveWith('wrong');
    expect(find.text('La contraseña no es correcta.'), findsOneWidget);
    await leaveWith('demo-pass');
    expect(find.byType(ChildHome), findsNothing);

    await tester.tap(find.text('Aprobar'));
    await tester.pumpAndSettle();
    expect(find.text('25 min disponibles'), findsOneWidget);
    expect(find.text('Por aprobar (1)'), findsNothing);
  }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

  testWidgets('without an answer from the server the PIN is still needed and stopping still locks', (tester) async {
    final calls = <String, dynamic>{};
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('cash/device_lock'), (call) async {
      calls[call.method] = call.arguments;
      return call.method == 'status' ? {'configured': true, 'permission': true, 'allowed': <String>[]} : null;
    });
    const device = ChildDevice('1', 'Emma', token: 'token');
    final api = _ChildApi();
    Future<void> settle() async {
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 300));
      }
    }

    Future<void> open() async {
      await tester.pumpWidget(ProviderScope(
        overrides: [childDeviceActionsProvider.overrideWith((ref, d) => ChildDeviceActions(d, api: api))],
        child: const MaterialApp(home: ChildHome(device: device)),
      ));
      await settle();
    }

    await open();
    expect(calls['setEndsAt']['millis'], greaterThan(0));
    api.answers = false;
    await tester.tap(find.text('Parar y guardar lo que queda'));
    await settle();
    expect(api.stopped, isTrue);
    expect(calls['setEndsAt']['millis'], 0);
    expect(find.text('9 min'), findsOneWidget);
    // Starting also works without the answer that follows.
    await tester.tap(find.text('Usar mi tiempo'));
    await settle();
    expect(calls['setEndsAt']['millis'], greaterThan(0));
    expect(calls['setEndsAt']['token'], 'token');
    expect(find.text('Parar y guardar lo que queda'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await open();
    await tester.tap(find.byTooltip('Para la persona adulta'));
    await settle();
    await tester.tap(find.text('Desvincular este dispositivo'));
    await settle();
    expect(find.text('PIN de la persona adulta'), findsOneWidget);
    expect(calls.containsKey('turnOff'), isFalse);
    await tester.pumpWidget(const SizedBox());
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('the device lock follows the minutes and needs the PIN', (tester) async {
    final calls = <String, dynamic>{};
    var configured = true;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('cash/device_lock'), (call) async {
      calls[call.method] = call.arguments;
      return switch (call.method) {
        'status' => {'configured': configured, 'permission': true, 'allowed': <String>[]},
        'checkPin' => call.arguments['pin'] == '2468' ? null : 'El PIN no es correcto.',
        'turnOff' => configured = false,
        'apps' => <Map>[],
        _ => null,
      };
    });
    final real = LocalChores(_email);
    final id = real.profiles().single.id;
    await real.adjust(id, 10, '');
    final device = ChildDevice(id, 'Emma', email: _email);
    await tester.pumpWidget(ProviderScope(child: MaterialApp(home: ChildHome(device: device))));
    await tester.pump();
    expect(DeviceLock.isSupported, isTrue);
    expect(calls['setEndsAt']['millis'], 0);

    await tester.tap(find.text('Usar mi tiempo'));
    await tester.pump();
    await tester.pump();
    final left = DateTime.fromMillisecondsSinceEpoch(calls['setEndsAt']['millis']).difference(DateTime.now());
    expect(left.inSeconds, inInclusiveRange(590, 600));

    await tester.tap(find.byTooltip('Para la persona adulta'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.text('Volver a la cuenta de la persona adulta'));
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.enterText(find.byType(TextField), '0000');
    await tester.tap(find.text('Continuar'));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('El PIN no es correcto.'), findsOneWidget);
    expect(calls.containsKey('turnOff'), isFalse);
    await tester.pumpWidget(const SizedBox());
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('on an iPhone Apple gives the permission and shows the apps', (tester) async {
    final calls = <String>[];
    var permission = false;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('cash/device_lock'), (call) async {
      calls.add(call.method);
      if (call.method == 'openPermission' && calls.where((c) => c == 'openPermission').length == 1) {
        throw PlatformException(code: 'lock', message: 'Este dispositivo no usa una cuenta infantil.');
      }
      if (call.method == 'openPermission') permission = true;
      return call.method == 'status'
          ? {'configured': true, 'permission': permission, 'allowed': <String>[], 'allowedCount': 2}
          : null;
    });
    await tester.pumpWidget(const MaterialApp(home: DeviceLockSettings(childName: 'Emma')));
    await tester.pumpAndSettle();
    expect(find.text('Falta un permiso de Apple'), findsOneWidget);
    await tester.tap(find.text('Dar permiso'));
    await tester.pumpAndSettle();
    expect(find.text('Este dispositivo no usa una cuenta infantil.'), findsOneWidget);
    await tester.tap(find.text('Dar permiso'));
    await tester.pumpAndSettle();
    expect(find.text('Bloqueo activo'), findsOneWidget);
    expect(find.text('Este dispositivo no usa una cuenta infantil.'), findsNothing);
    expect(find.text('2 apps elegidas.'), findsOneWidget);
    await tester.tap(find.text('Elegir apps'));
    await tester.pumpAndSettle();
    expect(calls, contains('chooseAllowed'));
    expect(calls, isNot(contains('apps')));
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('a child sees when iOS could not open the apps', (tester) async {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('cash/device_lock'), (call) async {
      if (call.method == 'setEndsAt') throw PlatformException(code: 'lock', message: 'Siguen bloqueadas.');
      return call.method == 'status'
          ? {'configured': true, 'permission': true, 'allowed': <String>[], 'allowedCount': 0}
          : null;
    });
    final device = ChildDevice(child().id, 'Emma', email: _email);
    await tester.pumpWidget(ProviderScope(child: MaterialApp(home: ChildHome(device: device))));
    await tester.pump();
    await tester.pump();
    expect(find.text('Siguen bloqueadas.'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));
}
