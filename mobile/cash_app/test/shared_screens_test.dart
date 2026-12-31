import 'dart:async';

import 'package:cash_app/api_client.dart';
import 'package:cash_app/auth_screen.dart';
import 'package:cash_app/backup.dart';
import 'package:cash_app/chores.dart';
import 'package:cash_app/home_shell.dart';
import 'package:cash_app/household_actions.dart';
import 'package:cash_app/language.dart';
import 'package:cash_app/models.dart';
import 'package:cash_app/providers.dart';
import 'package:cash_app/storage.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'screen_checker.dart';

class _Chores implements ChoreActions {
  @override
  Future<String> linkCode(ChildProfile child) async => 'ABCD2345';
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Household implements HouseholdActions {
  Backup? restored;
  @override
  Future<void> refresh() async {}
  @override
  Future<void> restore(Backup copy) async => restored = copy;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Answers when the test says so.
class _SlowApi extends ApiClient {
  final session = Completer<ApiSession>();
  _SlowApi() : super(baseUrl: 'http://localhost:1');
  @override
  Future<ApiSession> login(String email, String password) => session.future;
}

/// What only a shared household shows. The data is put in directly, so there is no server.
void main() {
  const skip = AppConfig.apiUrl == '' ? 'Run it with --dart-define=CASH_API_URL=http://localhost:1' : null;
  if (skip != null) return test('the screens of a shared household', () {}, skip: skip);

  testScreens('signing in to a shared household', (screens) async {
    SharedPreferences.setMockInitialValues({});
    globalPrefs = await SharedPreferences.getInstance();
    await screens.show(const RealAuthScreen(), container: ProviderContainer());
    final page = find.byType(SingleChildScrollView).first;
    for (final mode in ['¿Olvidaste tu contraseña?', 'Crear Cuenta']) {
      screens.place = '"$mode"';
      await screens.press(page, find.text(shown(mode)));
      await screens.goDown(page);
    }
    screens.place = 'A child\'s device';
    await screens.press(page, find.text(shown('Es el dispositivo de un hijo o hija')));
    await screens.checkForm();
  });

  testWidgets('the language cannot change while someone is signing in', (tester) async {
    SharedPreferences.setMockInitialValues({'cash_language': 'es'});
    globalPrefs = await SharedPreferences.getInstance();
    final api = _SlowApi();
    final container = ProviderContainer(overrides: [apiClientProvider.overrideWithValue(api)]);
    addTearDown(container.dispose);
    // The app does this first. Another test can have left English.
    container.read(languageProvider);
    await tester.pumpWidget(UncontrolledProviderScope(
        container: container, child: const MaterialApp(home: RealAuthScreen())));
    final language = find.widgetWithText(TextButton, 'English');
    await tester.enterText(find.widgetWithText(TextField, 'Correo Electrónico'), 'ana@example.com');
    await tester.enterText(find.widgetWithText(TextField, 'Contraseña'), 'demo-pass-1');
    expect(tester.widget<TextButton>(language).enabled, isTrue);

    await tester.tap(find.widgetWithText(FilledButton, 'Iniciar Sesión'));
    await tester.pump();
    expect(tester.widget<TextButton>(language).enabled, isFalse);

    api.session.complete(ApiSession('token',
        RegisteredUser(id: '1', fullName: 'Ana Demo', email: 'ana@example.com', passwordHash: '', role: 'Titular')));
    await tester.pumpAndSettle();
    expect(container.read(authSessionProvider)?.fullName, 'Ana Demo');
    expect(tester.widget<TextButton>(language).enabled, isTrue);
  });

  testScreens('a shared household', (screens) async {
    final tester = screens.tester;
    SharedPreferences.setMockInitialValues({});
    globalPrefs = await SharedPreferences.getInstance();
    final container = ProviderContainer(overrides: [choreActionsProvider.overrideWithValue(_Chores())]);
    container.read(authSessionProvider.notifier).state =
        RegisteredUser(id: '1', fullName: 'Ana Demo', email: 'ana@example.com', passwordHash: '', role: 'Titular');
    container.read(syncStatusProvider.notifier).state =
        const SyncStatus(loadedOnce: true, pending: 2, error: 'No hay conexión con el servidor.');
    container.read(householdMembersProvider.notifier).state = [
      HouseholdMember(id: '1', name: 'Ana Demo', email: 'ana@example.com', isOwner: true),
      HouseholdMember(id: '2', name: 'Luis Demo', email: 'luis@example.com'),
    ];
    container.read(pendingInvitationsProvider.notifier).state = [
      EmailInvitation(id: 'i', invitedName: 'Mariana Demo', invitedEmail: 'mariana@example.com', token: 'demo'),
    ];
    container.read(childrenProvider.notifier).state = [
      const ChildProfile(id: 'c', name: 'Sofía', balanceMinutes: 90, hasLinkedDevice: true),
    ];
    await screens.show(const CompleteHomeShell(), container: container);
    final list = find.byType(ListView).first;

    for (final (tab, name, options) in [
      (3, 'Luis Demo', ['Quitar del hogar', 'Hacer titular']),
      (4, 'Sofía', ['Vincular su dispositivo', 'Desvincular dispositivos']),
    ]) {
      screens.place = 'Tab $tab';
      container.read(navIndexProvider.notifier).state = tab;
      await tester.pumpAndSettle();
      await screens.goDown(list);
      for (final option in options) {
        screens.place = 'Option "$option"';
        if (!await screens.press(list, find.byTooltip(tr('Opciones de {}', [name])))) continue;
        await screens.check();
        await tester.tap(find.text(shown(option)));
        await tester.pumpAndSettle();
        await screens.checkForm();
      }
    }

    screens.place = 'Deleting the account of the owner';
    container.read(navIndexProvider.notifier).state = 3;
    await tester.pumpAndSettle();
    final delete = find.text(shown('Eliminar mi cuenta'));
    await screens.press(list, delete);
    if (find.textContaining(shown('Hay más personas en tu hogar')).evaluate().isEmpty) screens.report('it does not say what to do first');
    await screens.checkForm();

    // Alone in the household, the person can join another one.
    screens.place = 'Alone';
    container.read(householdMembersProvider.notifier).state = [
      HouseholdMember(id: '1', name: 'Ana Demo', email: 'ana@example.com', isOwner: true),
    ];
    container.read(navIndexProvider.notifier).state = 3;
    await tester.pumpAndSettle();
    if (!await screens.goDown(list, find.text(shown('Unirme')))) screens.report('it cannot join another household');

    screens.place = 'Deleting the account of someone alone';
    await screens.press(list, delete);
    if (find.textContaining('${shown('Se borran tu cuenta y todo lo anotado')}${tr(' en tu hogar')}').evaluate().isEmpty) screens.report('it does not say what is lost');
    await screens.checkForm();

    screens.place = 'Alone';
    final restore = find.text(shown('Restaurar una copia'));
    if (await screens.goDown(list, restore)) screens.report('a copy would mix with what is there');
    screens.place = 'Empty';
    container.read(childrenProvider.notifier).state = [];
    await tester.pumpAndSettle();
    if (!await screens.goDown(list, restore)) screens.report('it cannot restore a copy');
  });

  testScreens('restoring a copy in a shared household', (screens) async {
    final tester = screens.tester;
    SharedPreferences.setMockInitialValues({});
    globalPrefs = await SharedPreferences.getInstance();
    final household = _Household();
    final container = ProviderContainer(overrides: [householdActionsProvider.overrideWithValue(household)]);
    container.read(authSessionProvider.notifier).state =
        RegisteredUser(id: '1', fullName: 'Ana Demo', email: 'ana@example.com', passwordHash: '', role: 'Titular');
    final copy = Backup.shared(const {'movements': [{}]}, DateTime(2026, 12, 24));
    await screens.show(
        Scaffold(
            body: Consumer(
                builder: (context, ref, _) =>
                    TextButton(onPressed: () => restoreBackup(context, ref, copy), child: const Text('Open')))),
        container: container);

    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    screens.place = 'Question';
    await screens.check();
    expect(find.textContaining(tr('La copia es del {} y tiene {}.{}', ['24/12/2026', tr('1 movimiento'), ''])), findsOneWidget);
    await tester.tap(find.text(tr('Restaurar')));
    await tester.pumpAndSettle();
    expect(household.restored, copy);
    expect(find.text(tr('Copia restaurada.')), findsOneWidget);
  });
}
