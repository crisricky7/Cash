import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:timezone/timezone.dart' as tz;

import 'app_name.dart';
import 'language.dart';
import 'models.dart';
import 'planning.dart';
import 'providers.dart';
import 'storage.dart';

// ============================================================================
// AVISOS EN EL TELÉFONO, AUNQUE LA APP ESTÉ CERRADA
// ============================================================================
/// No lleva montos, porque se puede leer con el teléfono bloqueado.
typedef Reminder = ({int id, DateTime at, String title, String body});

const _hour = 9;
const _monthsAhead = 3; // Alcanza aunque la app no se abra en semanas
const _maxReminders = 50; // iPhone guarda hasta 64

/// Un aviso el día antes y otro el mismo día, con todo lo que vence esa fecha.
/// Incluye los de hoy aunque ya pasó la hora, porque el teléfono puede no haberlos mostrado todavía.
List<Reminder> plannedReminders(
    List<RecurringBillModel> bills,
    List<CreditInstallmentModel> installments,
    List<TxItem> movements,
    DateTime now,
    {List<AccountModel> loans = const []}) {
  final titles = <DateTime, List<String>>{};
  void add(DateTime day, String title) =>
      titles.putIfAbsent(day, () => []).add(title);

  final thisMonth = duePayments(bills, installments, movements, now)
      .where((p) => !p.isIncome)
      .toList();
  for (final p in thisMonth) {
    add(p.date, p.bill?.title ?? p.installment!.description);
  }
  for (final p in loanPayments(loans)) {
    // Una tarjeta se paga cada mes.
    for (var i = 0; i < (p.loan!.isCard ? _monthsAhead : 1); i++) {
      add(dueDateIn(DateTime(p.date.year, p.date.month + i), p.date.day),
          p.title);
    }
  }
  final pending =
      thisMonth.map((p) => p.installment?.id).whereType<String>().toSet();
  for (var i = 1; i < _monthsAhead; i++) {
    final month = DateTime(now.year, now.month + i);
    for (final b in bills) {
      if (!b.isIncome && b.isDueIn(month) && !b.isPaidIn(month)) {
        add(dueDateIn(month, b.dueDay), b.title);
      }
    }
    for (final c in installments) {
      // Las que quedarán si se paga una cada mes.
      final left = c.totalMonths -
          c.paidMonths -
          (pending.contains(c.id) ? 1 : 0) -
          (i - 1);
      if (left > 0) add(dueDateIn(month, c.paymentDueDay), c.description);
    }
  }

  final reminders = <Reminder>[
    for (final MapEntry(key: day, value: names) in titles.entries)
      for (final early in [true, false])
        (
          id: (day.year * 10000 + day.month * 100 + day.day) * 2 +
              (early ? 0 : 1),
          at: DateTime(day.year, day.month, day.day - (early ? 1 : 0), _hour),
          title: '${early ? tr('Mañana') : tr('Hoy')} ${names.length == 1 ? tr('vence un pago') : tr('vencen {} pagos', [names.length])}',
          body: names.map(trFilled).join(', '),
        )
  ]
      .where((r) => !r.at.isBefore(DateTime(now.year, now.month, now.day)))
      .toList()
    ..sort((a, b) => a.at.compareTo(b.at));
  return reminders.take(_maxReminders).toList();
}

/// Lo que el teléfono hace con los avisos.
abstract class ReminderDevice {
  bool get isSupported;

  /// Si la persona permite que la app muestre avisos.
  Future<bool> askPermission();

  /// Deja programados solo [reminders]. Uno cuya hora ya pasó sigue si estaba pendiente, pero no se agrega.
  Future<void> replaceAll(List<Reminder> reminders);
}

class PhoneReminders implements ReminderDevice {
  final _plugin = FlutterLocalNotificationsPlugin();
  Future<void>? _ready;
  Future<void> _last = Future.value();

  @override
  bool get isSupported =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  Future<void> _start() => _ready ??= _plugin.initialize(
          settings: const InitializationSettings(
        android: AndroidInitializationSettings('ic_reminder'),
        // El permiso se pide cuando la persona activa los avisos.
        iOS: DarwinInitializationSettings(
            requestAlertPermission: false,
            requestBadgePermission: false,
            requestSoundPermission: false),
      ));

  @override
  Future<bool> askPermission() async {
    await _start();
    final android = _plugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    final ios = _plugin.resolvePlatformSpecificImplementation<
        IOSFlutterLocalNotificationsPlugin>();
    return await (android?.requestNotificationsPermission() ??
            ios?.requestPermissions(alert: true, sound: true)) ??
        false;
  }

  Future<int> get scheduled async =>
      (await _plugin.pendingNotificationRequests()).length;

  /// Uno a la vez, para que queden los últimos.
  @override
  Future<void> replaceAll(List<Reminder> reminders) =>
      _last = _last.catchError((_) {}).then((_) async {
        await _start();
        final wanted = {for (final r in reminders) r.id};
        final pending = {
          for (final old in await _plugin.pendingNotificationRequests())
            old.id: old
        };
        for (final id in pending.keys) {
          if (!wanted.contains(id)) await _plugin.cancel(id: id);
        }
        for (final r in reminders) {
          final now = DateTime.now();
          var at = r.at;
          if (!at.isAfter(now)) {
            final late = pending[r.id];
            if (late == null ||
                (late.title == r.title && late.body == r.body)) {
              continue;
            }
            // Algo se pagó antes de que el teléfono lo mostrara.
            at = now.add(const Duration(minutes: 1));
          }
          await _plugin.zonedSchedule(
            id: r.id,
            title: r.title,
            body: r.body,
            // El mismo instante en cualquier zona.
            scheduledDate: tz.TZDateTime.from(at, tz.UTC),
            // Android puede tardar hasta una hora, y así no pide otro permiso.
            androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
            notificationDetails: NotificationDetails(
              android: AndroidNotificationDetails('payments', tr('Pagos por vencer'),
                  channelDescription:
                      tr('Avisa el día antes y el día en que vence un pago o una cuota')),
              iOS: const DarwinNotificationDetails(),
            ),
          );
        }
      });
}

final reminderDeviceProvider =
    Provider<ReminderDevice>((ref) => PhoneReminders());

const _onKey = 'cash_reminders_v1';

/// Es de este teléfono, no de la cuenta.
final remindersOnProvider =
    StateProvider<bool>((ref) => globalPrefs.getBool(_onKey) ?? false);

/// Mantiene los avisos al día con lo que falta pagar. Se observa mientras la app está abierta.
final reminderSyncProvider = Provider<void>((ref) {
  if (!ref.watch(remindersOnProvider)) return;
  final device = ref.watch(reminderDeviceProvider);
  // Los avisos ya programados pasan al idioma nuevo.
  ref.watch(languageProvider);
  ref.listen(authSessionProvider, (before, _) {
    // Al salir o cambiar de hogar, los avisos anteriores ya no corresponden.
    // Los del hogar nuevo se programan cuando llegan sus datos.
    if (before != null) unawaited(device.replaceAll(const []));
  });
  if (ref.watch(authSessionProvider) == null ||
      // Los datos del hogar todavía no llegan.
      ref.watch(accountsProvider).isEmpty) return;
  ref.watch(todayProvider);
  final reminders = plannedReminders(
      ref.watch(recurringBillsProvider),
      ref.watch(installmentsProvider),
      ref.watch(transactionsListProvider),
      ref.read(clockProvider)(),
      loans: ref.watch(debtsProvider));
  // Una actualización cambia varias listas seguidas.
  final timer = Timer(const Duration(seconds: 1),
      () => unawaited(device.replaceAll(reminders)));
  ref.onDispose(timer.cancel);
});

class RemindersSwitch extends ConsumerWidget {
  const RemindersSwitch({super.key});

  Future<void> _change(BuildContext context, WidgetRef ref, bool isOn) async {
    final device = ref.read(reminderDeviceProvider);
    final messenger = ScaffoldMessenger.of(context);
    final state = ref.read(remindersOnProvider.notifier);
    if (isOn && !await device.askPermission()) {
      messenger.showSnackBar(SnackBar(
          content: Text(
              tr('Permite las notificaciones de {} en los ajustes del teléfono y vuelve a intentarlo.', [appName]))));
      return;
    }
    // Primero se apaga, para que nada los programe otra vez mientras se quitan.
    state.state = isOn;
    await globalPrefs.setBool(_onKey, isOn);
    if (!isOn) await device.replaceAll(const []);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(reminderDeviceProvider).isSupported) {
      return const SizedBox.shrink();
    }
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      clipBehavior: Clip.antiAlias,
      child: SwitchListTile(
        secondary: const Icon(Icons.notifications_outlined),
        title: Text(tr('Avisos en este teléfono'),
            style: const TextStyle(fontWeight: FontWeight.bold)),
        subtitle: Text(
            tr('Entre las 9 y las 10 de la mañana, el día antes y el día en que vence un pago, una cuota, una tarjeta o un préstamo.')),
        value: ref.watch(remindersOnProvider),
        onChanged: (v) => _change(context, ref, v),
      ),
    );
  }
}
