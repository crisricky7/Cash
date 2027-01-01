import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:timezone/timezone.dart' as tz;

import 'app_name.dart';
import 'chores.dart';
import 'common_widgets.dart';
import 'language.dart';
import 'models.dart';
import 'planning.dart';
import 'providers.dart';
import 'storage.dart';
import 'upkeep.dart';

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

/// Uno por día con lo que toca o vence ese día, y lo que pidió avisar con anticipación.
List<Reminder> upkeepReminders(List<UpkeepItem> items, DateTime now) {
  final today = <DateTime, List<String>>{}, soon = <DateTime, List<String>>{};
  for (final item in items) {
    final due = item.dueDate;
    if (due == null) continue;
    today.putIfAbsent(due, () => []).add(item.title);
    if (item.noticeDays > 0) {
      soon
          .putIfAbsent(
              DateTime(due.year, due.month, due.day - item.noticeDays), () => [])
          .add('${item.title} (${DateFormat('dd/MM').format(due)})');
    }
  }
  return [
    for (final day in {...today.keys, ...soon.keys})
      if (!day.isBefore(DateTime(now.year, now.month, now.day)))
        (
          id: _upkeepIds + day.year * 10000 + day.month * 100 + day.day,
          at: DateTime(day.year, day.month, day.day, _hour),
          title: tr('Mantenimiento y vencimientos'),
          body: [
            if (today[day] case final names?) tr('Hoy: {}', [names.join(', ')]),
            if (soon[day] case final names?)
              tr('Pronto: {}', [names.join(', ')]),
          ].join(' • '),
        )
  ]..sort((a, b) => a.at.compareTo(b.at));
}

/// Los de pagos y los del hogar, sin pasar de lo que guarda un iPhone. Quedan los más próximos.
List<Reminder> nearestReminders(List<Reminder> payments, List<Reminder> upkeep) =>
    ([...payments, ...upkeep]..sort((a, b) => a.at.compareTo(b.at)))
        .take(_maxReminders)
        .toList();

/// Los números desde aquí son de mantenimientos y vencimientos. Los de pagos no llegan a 200 millones.
const _upkeepIds = 1000000000;

const _choreDays = 14; // Con los de pagos, no pasa de los 64 de iPhone

/// Uno por día con las tareas que faltan, desde el minuto [at] contado desde la medianoche.
List<Reminder> choreReminders(
    List<ChildProfile> children, DateTime now, int at) {
  final waiting = children.fold(0, (s, c) => s + c.requests.length);
  final reminders = <Reminder>[];
  for (var i = 0; i < _choreDays; i++) {
    final day = DateTime(now.year, now.month, now.day + i, at ~/ 60, at % 60);
    final parts = [
      for (final child in children)
        if (child.chores
                .where((c) => c.isLeftOn(
                    child.limits.atHome(day), child.limits.atHome(now)))
                .toList()
            case final left when left.isNotEmpty)
          '${child.name}: ${left.map((c) => c.title).join(', ')}',
      if (waiting > 0) tr('Por aprobar: {}', [waiting]),
    ];
    if (parts.isEmpty) continue;
    final dayNumber = DateTime.utc(day.year, day.month, day.day)
            .millisecondsSinceEpoch ~/
        Duration.millisecondsPerDay;
    reminders.add((
      // Negativo, para no repetir el de un pago. Con otra hora es otro aviso.
      id: -(dayNumber * 24 * 60 + at),
      at: day,
      title: tr('Tareas de hoy'),
      body: parts.join(' • '),
    ));
  }
  return reminders;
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
              android: r.id < 0
                  ? AndroidNotificationDetails('chores', tr('Tareas de hijos e hijas'),
                      channelDescription:
                          tr('Avisa una vez al día de las tareas que faltan'),
                      styleInformation: BigTextStyleInformation(r.body))
                  : r.id >= _upkeepIds
                      ? AndroidNotificationDetails('upkeep', tr('Mantenimiento y vencimientos'),
                          channelDescription:
                              tr('Avisa de lo que toca hacer en casa y de lo que vence'),
                          styleInformation: BigTextStyleInformation(r.body))
                      : AndroidNotificationDetails('payments', tr('Pagos por vencer'),
                      channelDescription:
                          tr('Avisa el día antes y el día en que vence un pago o una cuota'),
                      styleInformation: BigTextStyleInformation(r.body)),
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

const _choresKey = 'cash_chore_reminder_v1';

/// Desde qué minuto del día avisa de las tareas, o null si no avisa. También es de este teléfono.
final choreReminderProvider =
    StateProvider<int?>((ref) => globalPrefs.getInt(_choresKey));

/// Todos los avisos que tocan según lo que falta pagar y hacer, o null si los datos del hogar todavía no llegan.
final _planProvider = Provider<List<Reminder>?>((ref) {
  final hasPayments = ref.watch(remindersOnProvider);
  final choresAt = ref.watch(choreReminderProvider);
  // Los avisos ya programados pasan al idioma nuevo.
  ref.watch(languageProvider);
  if (ref.watch(authSessionProvider) == null ||
      ref.watch(accountsProvider).isEmpty) return null;
  ref.watch(todayProvider);
  final now = ref.read(clockProvider)();
  List<Reminder> ofChores(List<ChildProfile> children) =>
      choresAt == null ? const [] : choreReminders(children, now, choresAt);
  // Los perfiles se leen otra vez cada minuto, y casi siempre los avisos quedan iguales.
  ref.watch(childrenProvider.select((c) => ofChores(c).join()));
  return [
    if (hasPayments)
      ...nearestReminders(
          plannedReminders(
              ref.watch(recurringBillsProvider),
              ref.watch(installmentsProvider),
              ref.watch(transactionsListProvider),
              now,
              loans: ref.watch(debtsProvider)),
          upkeepReminders(ref.watch(upkeepProvider), now)),
    ...ofChores(ref.read(childrenProvider)),
  ];
});

/// Mantiene los avisos del teléfono al día. Se observa mientras la app está abierta.
final reminderSyncProvider = Provider<void>((ref) {
  if (!ref.watch(remindersOnProvider) &&
      ref.watch(choreReminderProvider) == null) return;
  final device = ref.watch(reminderDeviceProvider);
  ref.listen(authSessionProvider, (before, _) {
    // Al salir o cambiar de hogar, los avisos anteriores ya no corresponden.
    // Los del hogar nuevo se programan cuando llegan sus datos.
    if (before != null) unawaited(device.replaceAll(const []));
  });
  final reminders = ref.watch(_planProvider);
  if (reminders == null) return;
  // Una actualización cambia varias listas seguidas.
  final timer = Timer(const Duration(seconds: 1),
      () => unawaited(device.replaceAll(reminders)));
  ref.onDispose(timer.cancel);
});

/// Pide el permiso del teléfono. Si no lo tiene, dice cómo darlo.
Future<bool> _isAllowed(BuildContext context, ReminderDevice device) async {
  final messenger = ScaffoldMessenger.of(context);
  if (await device.askPermission()) return true;
  messenger.showSnackBar(SnackBar(
      content: Text(
          tr('Permite las notificaciones de {} en los ajustes del teléfono y vuelve a intentarlo.', [appName]))));
  return false;
}

class RemindersSwitch extends ConsumerWidget {
  const RemindersSwitch({super.key});

  Future<void> _change(BuildContext context, WidgetRef ref, bool isOn) async {
    final device = ref.read(reminderDeviceProvider);
    final state = ref.read(remindersOnProvider.notifier);
    if (isOn && !await _isAllowed(context, device)) return;
    // Primero se apaga, para que nada los programe otra vez mientras se quitan.
    state.state = isOn;
    final others = ref.read(_planProvider) ?? const [];
    await globalPrefs.setBool(_onKey, isOn);
    if (!isOn) await device.replaceAll(others);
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
            tr('Entre las 9 y las 10 de la mañana, el día antes y el día en que vence un pago, una cuota, una tarjeta o un préstamo. También lo que toca hacer o vence en casa, con la anticipación que elijas en cada cosa.')),
        value: ref.watch(remindersOnProvider),
        onChanged: (v) => _change(context, ref, v),
      ),
    );
  }
}

class ChoreReminderSwitch extends ConsumerWidget {
  const ChoreReminderSwitch({super.key});

  static const _firstTime = 16 * 60; // Después de clases

  Future<void> _change(BuildContext context, WidgetRef ref, bool isOn) async {
    final device = ref.read(reminderDeviceProvider);
    final state = ref.read(choreReminderProvider.notifier);
    if (!isOn) {
      state.state = null;
      // No se quitan todos, porque uno de pagos puede estar por mostrarse.
      final others = ref.read(_planProvider) ?? const [];
      await globalPrefs.remove(_choresKey);
      return device.replaceAll(others);
    }
    if (!await _isAllowed(context, device)) return;
    state.state = _firstTime;
    await globalPrefs.setInt(_choresKey, _firstTime);
  }

  Future<void> _changeTime(BuildContext context, WidgetRef ref, int at) async {
    final state = ref.read(choreReminderProvider.notifier);
    final picked = await pickHour(context, at);
    if (picked == at) return;
    state.state = picked;
    await globalPrefs.setInt(_choresKey, picked);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(reminderDeviceProvider).isSupported) {
      return const SizedBox.shrink();
    }
    final at = ref.watch(choreReminderProvider);
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SwitchListTile(
            secondary: const Icon(Icons.notifications_outlined),
            title: Text(tr('Aviso diario en este teléfono'),
                style: const TextStyle(fontWeight: FontWeight.bold)),
            subtitle: Text(at == null
                ? tr('Una vez al día, con las tareas que faltan.')
                : tr('Cada día desde las {}, con las tareas que faltan. Puede tardar un poco en llegar.', [hourLabel(at)])),
            value: at != null,
            onChanged: (v) => _change(context, ref, v),
          ),
          if (at != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
              child: TextButton.icon(
                onPressed: () => _changeTime(context, ref, at),
                icon: const Icon(Icons.schedule),
                label: Text(tr('Cambiar la hora')),
              ),
            ),
        ],
      ),
    );
  }
}
