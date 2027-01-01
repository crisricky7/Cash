import 'dart:convert';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'api_client.dart';
import 'household_actions.dart';
import 'language.dart';
import 'providers.dart';
import 'storage.dart';

// ============================================================================
// TAREAS DE HIJOS E HIJAS, Y LOS MINUTOS QUE GANAN
// ============================================================================
// El orden es el que usa la API.
enum ChoreRepeat {
  once('Una vez'),
  daily('Cada día'),
  weekly('Cada semana');

  final String label;
  const ChoreRepeat(this.label);
}

enum ChoreStatus { pending, approved, rejected }

const maxChoreMinutes = 600;
const maxAdjustmentMinutes = 1440;

/// Los días de una tarea diaria, en un número como el de la API: 1 es lunes, 2 martes, 4 miércoles...
const everyDay = 127;
const weekdayNames = [
  'Lunes', 'Martes', 'Miércoles', 'Jueves', 'Viernes', 'Sábado', 'Domingo' //
];

bool _includes(int days, DateTime date) => days >> (date.weekday - 1) & 1 == 1;

class Chore {
  final String id;
  final String title;
  final int minutes;
  final ChoreRepeat repeat;

  /// null: todavía por hacer hoy, esta semana o la única vez.
  final ChoreStatus? status;
  final int days;

  /// Una tarea diaria solo toca en sus días.
  final bool isDueToday;
  const Chore(this.id, this.title, this.minutes, this.repeat,
      {this.status, this.days = everyDay, this.isDueToday = true});

  bool get canBeDone =>
      isDueToday && (status == null || status == ChoreStatus.rejected);

  /// Si el día [date] todavía hay que hacerla, según lo que se sabe en [today].
  bool isLeftOn(DateTime date, DateTime today) =>
      _includes(days, date) &&
      (status == null ||
          status == ChoreStatus.rejected ||
          LocalChores.periodOf(repeat, date) !=
              LocalChores.periodOf(repeat, today));

  /// Lo que ve el hijo o hija: lo que toca hoy, y lo que ya hizo aunque los días hayan cambiado.
  bool get isForToday =>
      isDueToday ||
      status == ChoreStatus.pending ||
      status == ChoreStatus.approved;

  String get repeatLabel => switch ((repeat, days)) {
        (ChoreRepeat.daily, 31) => tr('Lunes a viernes'),
        (ChoreRepeat.daily, 96) => tr('Sábado y domingo'),
        (ChoreRepeat.daily, != everyDay) => [
            for (final (i, name) in weekdayNames.indexed)
              if (days >> i & 1 == 1) trFilled(name).substring(0, 3)
          ].join(', '),
        _ => trFilled(repeat.label),
      };
}

/// Tareas de ejemplo, para no empezar de cero. Los minutos y los días se pueden cambiar después.
List<Chore> choreIdeas() => [
      Chore('', tr('Tender la cama'), 5, ChoreRepeat.daily),
      Chore('', tr('Guardar los juguetes'), 10, ChoreRepeat.daily),
      Chore('', tr('Poner la mesa'), 5, ChoreRepeat.daily),
      Chore('', tr('Lavar los platos'), 15, ChoreRepeat.daily),
      Chore('', tr('Leer un rato'), 15, ChoreRepeat.daily),
      Chore('', tr('Dar de comer a la mascota'), 5, ChoreRepeat.daily),
      Chore('', tr('Hacer los deberes'), 20, ChoreRepeat.daily, days: 31),
      Chore('', tr('Preparar la mochila'), 5, ChoreRepeat.daily, days: 31),
      Chore('', tr('Ordenar el cuarto'), 20, ChoreRepeat.weekly),
      Chore('', tr('Barrer la casa'), 15, ChoreRepeat.weekly),
      Chore('', tr('Sacar la basura'), 10, ChoreRepeat.weekly),
      Chore('', tr('Regar las plantas'), 10, ChoreRepeat.weekly),
      Chore('', tr('Doblar y guardar la ropa'), 15, ChoreRepeat.weekly),
      Chore('', tr('Ayudar a cocinar'), 20, ChoreRepeat.weekly),
      Chore('', tr('Limpiar el baño'), 30, ChoreRepeat.weekly),
    ];

class ChoreRequest {
  final String id;
  final String title;
  final int minutes;
  final DateTime createdAt;
  const ChoreRequest(this.id, this.title, this.minutes, this.createdAt);
}

class ScreenTimeEntry {
  final int minutes;
  final String description;
  final DateTime date;
  const ScreenTimeEntry(this.minutes, this.description, this.date);
}

/// Cuánto y cuándo se pueden usar los minutos. Son las mismas reglas de la API (ScreenTime.cs).
class UseLimits {
  final int? dailyMinutes;

  /// El horario, en minutos desde la medianoche. Están los dos, o ninguno.
  final int? from;
  final int? to;

  /// Los límites del sábado y el domingo, si son distintos.
  final UseLimits? weekend;

  /// La hora del hogar según el servidor. Sin servidor vale la hora del dispositivo.
  final int? utcOffsetMinutes;
  const UseLimits(
      {this.dailyMinutes,
      this.from,
      this.to,
      this.weekend,
      this.utcOffsetMinutes});

  factory UseLimits.fromJson(Map<String, dynamic> j) => UseLimits(
      dailyMinutes: j['dailyLimitMinutes'],
      from: j['allowedFromMinute'],
      to: j['allowedToMinute'],
      weekend: j['weekend'] == null ? null : UseLimits.fromJson(j['weekend']),
      utcOffsetMinutes: j['utcOffsetMinutes']);

  Map<String, dynamic> toJson() => {
        'dailyLimitMinutes': dailyMinutes,
        'allowedFromMinute': from,
        'allowedToMinute': to,
        'weekend': weekend?.toJson(),
      };

  bool get isEmpty =>
      dailyMinutes == null && from == null && (weekend?.isEmpty ?? true);

  /// [date] con el reloj del hogar. Un teléfono en otro país puede estar en otro día.
  DateTime atHome(DateTime date) {
    final offset = utcOffsetMinutes;
    return offset == null
        ? date
        : date.toUtc().add(Duration(minutes: offset));
  }

  UseLimits _on(DateTime date) =>
      atHome(date).weekday >= DateTime.saturday ? weekend ?? this : this;

  /// Hasta cuándo se pueden usar los minutos si se empieza en [start]. Es [start] cuando no se puede.
  DateTime endFrom(DateTime start, int balance, int usedToday) {
    final UseLimits(dailyMinutes: daily, :from, to: lastMinute) = _on(start);
    final minutes =
        daily == null ? balance : min(balance, max(0, daily - usedToday));
    final end = start.add(Duration(minutes: minutes));
    final local = atHome(start);
    // El viernes y el domingo terminan a medianoche si al día siguiente hay otros límites.
    final changesAtMidnight = weekend != null &&
        (local.weekday == DateTime.friday || local.weekday == DateTime.sunday);
    final to = lastMinute ?? (changesAtMidnight ? 24 * 60 : null);
    if (to == null) return end;
    final time = Duration(
        hours: local.hour,
        minutes: local.minute,
        seconds: local.second,
        milliseconds: local.millisecond,
        microseconds: local.microsecond);
    if (time < Duration(minutes: from ?? 0) || time >= Duration(minutes: to)) {
      return start;
    }
    final closes = start.add(Duration(minutes: to) - time);
    return closes.isBefore(end) ? closes : end;
  }

  /// Por qué no se pueden usar minutos ahora, o null si se puede.
  String? whyNot(DateTime now, int usedToday) {
    final UseLimits(dailyMinutes: daily, :from, :to) = _on(now);
    if (daily != null && usedToday >= daily) {
      return tr('El límite de hoy es de {} y ya se usó.', [minutesLabel(daily)]);
    }
    return endFrom(now, 1, 0).isAfter(now)
        ? null
        : tr('El horario para usar el tiempo es de {} a {}.', [hourLabel(from!), hourLabel(to!)]);
  }

  String get _ownLabel => dailyMinutes == null && from == null
      ? tr('sin límites')
      : [
          if (dailyMinutes != null)
            tr('hasta {} por día', [minutesLabel(dailyMinutes!)]),
          if (from != null) tr('de {} a {}', [hourLabel(from!), hourLabel(to!)]),
        ].join(' • ');

  String get label => weekend == null
      ? _ownLabel[0].toUpperCase() + _ownLabel.substring(1)
      : tr('Lunes a viernes: {}\nFin de semana: {}', [_ownLabel, weekend!._ownLabel]);
}

String hourLabel(int minute) =>
    '${'${minute ~/ 60}'.padLeft(2, '0')}:${'${minute % 60}'.padLeft(2, '0')}';

/// Un minuto empezado cuenta, así parar y seguir nunca da tiempo gratis.
int _minutesUsed(DateTime start, DateTime end, int balance) =>
    (end.difference(start).inMilliseconds / 60000).ceil().clamp(0, balance);

/// Un día de un hijo o hija. Lo ganado incluye los minutos extra, y lo quitado es lo que descontó una persona adulta.
class ChildDay {
  final int choresDone;
  final int earned;
  final int used;
  final int removed;
  const ChildDay(this.choresDone, this.earned, this.used, this.removed);

  bool get isEmpty => choresDone + earned + used + removed == 0;
}

/// Una semana, de lunes a domingo.
class ChildWeek {
  final DateTime start;
  final List<ChildDay> days;
  const ChildWeek(this.start, this.days);

  ChildDay get total => days.fold(
      const ChildDay(0, 0, 0, 0),
      (s, d) => ChildDay(s.choresDone + d.choresDone, s.earned + d.earned,
          s.used + d.used, s.removed + d.removed));

  factory ChildWeek.fromServer(Map<String, dynamic> j) =>
      ChildWeek(DateTime.parse(j['start']), [
        for (final d in j['days'])
          ChildDay(d['choresDone'], d['earnedMinutes'], d['usedMinutes'],
              d['removedMinutes'])
      ]);
}

const _usedDescription = 'Tiempo de uso';

/// Lo que se muestra de un hijo o hija, venga del dispositivo o del servidor.
class ChildProfile {
  final String id;
  final String name;
  final int balanceMinutes;

  /// Cuándo se acaban los minutos, si los está usando.
  final DateTime? timerEndsAt;
  final DateTime? timerStartedAt;
  final UseLimits limits;
  final int usedTodayMinutes;
  final bool hasLinkedDevice;
  final List<Chore> chores;
  final List<ChoreRequest> requests;
  final List<ScreenTimeEntry> history;

  const ChildProfile({
    required this.id,
    required this.name,
    this.balanceMinutes = 0,
    this.timerEndsAt,
    this.timerStartedAt,
    this.limits = const UseLimits(),
    this.usedTodayMinutes = 0,
    this.hasLinkedDevice = false,
    this.chores = const [],
    this.requests = const [],
    this.history = const [],
  });

  /// Como queda al parar, hasta que se sepa el saldo final.
  ChildProfile stopped(DateTime now) {
    final start = timerStartedAt;
    if (start == null) {
      // Lo guardado por una versión anterior no dice cuándo empezó.
      return _withTimer(null, null, available(now).inMinutes, usedTodayMinutes);
    }
    final end = isUsingTime(now) ? now : timerEndsAt!;
    final used = _minutesUsed(start, end, balanceMinutes);
    return _withTimer(null, null, balanceMinutes - used, usedTodayMinutes + used);
  }

  /// Como queda al empezar a usar los minutos, hasta que el servidor lo confirme.
  ChildProfile started(DateTime now) => isUsingTime(now)
      ? this
      : _withTimer(now, limits.endFrom(now, balanceMinutes, usedTodayMinutes),
          balanceMinutes, usedTodayMinutes);

  ChildProfile _withTimer(
          DateTime? start, DateTime? end, int balance, int usedToday) =>
      ChildProfile(
        id: id,
        name: name,
        balanceMinutes: balance,
        timerStartedAt: start,
        timerEndsAt: end,
        limits: limits,
        usedTodayMinutes: usedToday,
        hasLinkedDevice: hasLinkedDevice,
        chores: chores,
        requests: requests,
        history: history,
      );

  bool hasChore(String title) =>
      chores.any((c) => c.title.toLowerCase() == title.toLowerCase());

  bool isUsingTime(DateTime now) => timerEndsAt?.isAfter(now) ?? false;

  Duration available(DateTime now) => timerEndsAt == null
      ? Duration(minutes: balanceMinutes)
      : isUsingTime(now)
          ? timerEndsAt!.difference(now)
          : Duration.zero;

  /// El servidor dice cuántos segundos quedan, para que no importe si el reloj del dispositivo está mal.
  factory ChildProfile.fromServer(Map<String, dynamic> j, DateTime receivedAt) =>
      ChildProfile(
        id: j['id'],
        name: j['name'],
        balanceMinutes: j['balanceMinutes'],
        timerEndsAt: j['secondsLeft'] == null
            ? null
            : receivedAt.add(Duration(seconds: j['secondsLeft'])),
        timerStartedAt: j['secondsUsed'] == null
            ? null
            : receivedAt.subtract(Duration(seconds: j['secondsUsed'])),
        limits: UseLimits.fromJson(j),
        // Lo guardado por una versión anterior no lo tiene.
        usedTodayMinutes: j['usedTodayMinutes'] ?? 0,
        hasLinkedDevice: j['hasLinkedDevice'],
        chores: [
          for (final c in j['chores'])
            Chore(c['id'], c['title'], c['minutes'],
                ChoreRepeat.values[c['repeat']],
                status: c['status'] == null
                    ? null
                    : ChoreStatus.values[c['status']],
                // Lo guardado por una versión anterior no los tiene.
                days: c['days'] ?? everyDay,
                isDueToday: c['isDueToday'] ?? true)
        ],
        requests: [
          for (final r in j['requests'])
            ChoreRequest(r['id'], r['title'], r['minutes'],
                DateTime.parse(r['createdAt']).toLocal())
        ],
        history: [
          for (final h in j['history'])
            ScreenTimeEntry(h['minutes'], h['description'],
                DateTime.parse(h['date']).toLocal())
        ],
      );
}

String minutesLabel(int minutes) {
  final hours = minutes.abs() ~/ 60;
  final rest = minutes.abs() % 60;
  return [
    if (hours > 0) '$hours h',
    if (rest > 0 || hours == 0) '$rest min',
  ].join(' ');
}

String countdownLabel(Duration left) {
  String two(int n) => n.toString().padLeft(2, '0');
  final seconds = (left.inMilliseconds / 1000).ceil();
  final hours = seconds ~/ 3600;
  return '${hours > 0 ? '$hours:' : ''}${two(seconds ~/ 60 % 60)}:${two(seconds % 60)}';
}

final childrenProvider = StateProvider<List<ChildProfile>>((ref) {
  final user = ref.watch(authSessionProvider);
  if (user == null || AppConfig.isShared) return [];
  // Cada día las tareas vuelven a empezar.
  ref.watch(todayProvider);
  return LocalChores(user.email).profiles();
});

/// Lo que hace una persona adulta con las tareas. Lanza [CashActionException] cuando no se puede completar.
abstract class ChoreActions {
  Future<void> refresh();
  Future<void> addChild(String name);
  Future<void> renameChild(ChildProfile child, String name);
  Future<void> deleteChild(ChildProfile child);
  Future<void> addChore(
      List<String> childIds, String title, int minutes, ChoreRepeat repeat,
      {int days = everyDay});
  Future<void> updateChore(
      Chore chore, String title, int minutes, ChoreRepeat repeat,
      {int days = everyDay});
  Future<void> deleteChore(Chore chore);

  /// Da los minutos sin esperar a que el hijo o hija la marque.
  Future<void> completeChore(Chore chore);
  Future<void> review(ChoreRequest request, {required bool approve});
  Future<void> adjustMinutes(ChildProfile child, int minutes, String reason);
  Future<void> setLimits(ChildProfile child, UseLimits limits);
  Future<void> startTimer(ChildProfile child);

  /// Las últimas cuatro semanas, la más reciente primero.
  Future<List<ChildWeek>> weeks(ChildProfile child);
  Future<void> stopTimer(ChildProfile child);

  /// Un código para vincular el dispositivo del hijo o hija. Solo en un hogar compartido.
  Future<String> linkCode(ChildProfile child);
  Future<void> unlinkDevices(ChildProfile child);
}

final choreActionsProvider = Provider<ChoreActions>((ref) => AppConfig.isShared
    ? SharedChoreActions(ref, ref.watch(apiClientProvider))
    : LocalChoreActions(ref));

class SharedChoreActions implements ChoreActions {
  final Ref _ref;
  final ApiClient _api;
  final Future<void> Function()? _refresh;
  SharedChoreActions(this._ref, this._api, {Future<void> Function()? refresh})
      : _refresh = refresh;

  @override
  Future<void> refresh() =>
      _refresh?.call() ?? _ref.read(householdActionsProvider).refresh();

  Future<T> _change<T>(Future<T> Function() request) async {
    try {
      return await request();
    } finally {
      // También tras un error: puede que otra persona lo haya cambiado. Si la sesión venció, esto la cierra.
      await refresh();
    }
  }

  @override
  Future<void> addChild(String name) =>
      _change(() => _api.post('/api/children', {'name': name}));
  @override
  Future<void> renameChild(ChildProfile child, String name) =>
      _change(() => _api.put('/api/children/${child.id}', {'name': name}));
  @override
  Future<void> deleteChild(ChildProfile child) =>
      _change(() => _api.delete('/api/children/${child.id}'));
  @override
  Future<void> addChore(List<String> childIds, String title, int minutes,
          ChoreRepeat repeat, {int days = everyDay}) =>
      _change(() => _api.post('/api/chores', {
            'childIds': childIds,
            'title': title,
            'minutes': minutes,
            'repeat': repeat.index,
            'days': days,
          }));
  @override
  Future<void> updateChore(
          Chore chore, String title, int minutes, ChoreRepeat repeat,
          {int days = everyDay}) =>
      _change(() => _api.put('/api/chores/${chore.id}', {
            'title': title,
            'minutes': minutes,
            'repeat': repeat.index,
            'days': days,
          }));
  @override
  Future<void> deleteChore(Chore chore) =>
      _change(() => _api.delete('/api/chores/${chore.id}'));
  @override
  Future<void> completeChore(Chore chore) =>
      _change(() => _api.post('/api/chores/${chore.id}/done', {}));
  @override
  Future<void> review(ChoreRequest request, {required bool approve}) =>
      _change(() => _api.post(
          '/api/chore-requests/${request.id}/${approve ? 'approve' : 'reject'}',
          {}));
  @override
  Future<void> adjustMinutes(ChildProfile child, int minutes, String reason) =>
      _change(() => _api.post('/api/children/${child.id}/minutes',
          {'minutes': minutes, 'reason': reason}));
  @override
  Future<List<ChildWeek>> weeks(ChildProfile child) async => [
        for (final w in await _api.get('/api/children/${child.id}/weeks'))
          ChildWeek.fromServer(w)
      ];
  @override
  Future<void> setLimits(ChildProfile child, UseLimits limits) => _change(
      () => _api.put('/api/children/${child.id}/limits', limits.toJson()));
  @override
  Future<void> startTimer(ChildProfile child) =>
      _change(() => _api.post('/api/children/${child.id}/timer/start', {}));
  @override
  Future<void> stopTimer(ChildProfile child) =>
      _change(() => _api.post('/api/children/${child.id}/timer/stop', {}));
  @override
  Future<String> linkCode(ChildProfile child) async =>
      (await _api.post('/api/children/${child.id}/link-code', {}))['code'];
  @override
  Future<void> unlinkDevices(ChildProfile child) =>
      _change(() => _api.delete('/api/children/${child.id}/devices'));
}

class LocalChoreActions implements ChoreActions {
  final Ref _ref;
  LocalChoreActions(this._ref);

  LocalChores get _store => LocalChores(_ref.read(authSessionProvider)?.email ??
      (throw CashActionException(tr('Vuelve a entrar para continuar.'))));

  @override
  Future<void> refresh() async =>
      _ref.read(childrenProvider.notifier).state = _store.profiles();

  Future<void> _change(Future<void> Function(LocalChores store) change) async {
    await change(_store);
    await refresh();
  }

  @override
  Future<void> addChild(String name) => _change((s) => s.addChild(name));
  @override
  Future<void> renameChild(ChildProfile child, String name) =>
      _change((s) => s.renameChild(child.id, name));
  @override
  Future<void> deleteChild(ChildProfile child) =>
      _change((s) => s.deleteChild(child.id));
  @override
  Future<void> addChore(List<String> childIds, String title, int minutes,
          ChoreRepeat repeat, {int days = everyDay}) =>
      _change((s) => s.addChore(childIds, title, minutes, repeat, days: days));
  @override
  Future<void> updateChore(
          Chore chore, String title, int minutes, ChoreRepeat repeat,
          {int days = everyDay}) =>
      _change(
          (s) => s.updateChore(chore.id, title, minutes, repeat, days: days));
  @override
  Future<void> deleteChore(Chore chore) =>
      _change((s) => s.deleteChore(chore.id));
  @override
  Future<void> completeChore(Chore chore) =>
      _change((s) => s.complete(chore.id, byChild: false));
  @override
  Future<void> review(ChoreRequest request, {required bool approve}) =>
      _change((s) => s.review(request.id, approve: approve));
  @override
  Future<void> adjustMinutes(ChildProfile child, int minutes, String reason) =>
      _change((s) => s.adjust(child.id, minutes, reason));
  @override
  Future<List<ChildWeek>> weeks(ChildProfile child) async =>
      _store.weeks(child.id);
  @override
  Future<void> setLimits(ChildProfile child, UseLimits limits) =>
      _change((s) => s.setLimits(child.id, limits));
  @override
  Future<void> startTimer(ChildProfile child) =>
      _change((s) => s.startTimer(child.id));
  @override
  Future<void> stopTimer(ChildProfile child) =>
      _change((s) => s.stopTimer(child.id));
  @override
  Future<String> linkCode(ChildProfile child) => throw CashActionException(
      tr('Para vincular otro dispositivo hace falta conectar la app a un servidor.'));
  @override
  Future<void> unlinkDevices(ChildProfile child) async {}
}

/// Las tareas guardadas en este dispositivo, con las mismas reglas que la API (ScreenTime.cs).
class LocalChores {
  final String email;
  final DateTime Function() _clock;
  LocalChores(this.email, {DateTime Function()? clock})
      : _clock = clock ?? DateTime.now;

  String get _key => 'cash_u_${email.toLowerCase().trim()}_children';

  List<Map<String, dynamic>> load() {
    final raw = globalPrefs.getString(_key);
    return raw == null
        ? []
        : (jsonDecode(raw) as List).cast<Map<String, dynamic>>();
  }

  Future<void> _save(List<Map<String, dynamic>> children) =>
      globalPrefs.setString(_key, jsonEncode(children));

  static String _id() => '${newLocalId()}${Random().nextInt(1 << 20)}';
  static List<Map<String, dynamic>> _list(Map<String, dynamic> j, String key) =>
      (j[key] as List).cast<Map<String, dynamic>>();
  static int _balance(Map<String, dynamic> child) =>
      _list(child, 'history').fold(0, (s, h) => s + (h['minutes'] as int));
  static DateTime? _startedAt(Map<String, dynamic> child) =>
      DateTime.tryParse(child['timerStartedAt'] ?? '');

  static DateTime? _endsAt(Map<String, dynamic> child) {
    final start = _startedAt(child);
    return start == null
        ? null
        : UseLimits.fromJson(child)
            .endFrom(start, _balance(child), _usedOn(child, start));
  }

  static String _day(DateTime date) => date.toIso8601String().substring(0, 10);

  static int _usedOn(Map<String, dynamic> child, DateTime date) =>
      child['usageDay'] == _day(date) ? child['usageDayMinutes'] : 0;

  /// El día, o el lunes de la semana, para el que cuenta. Una tarea cuenta una vez por periodo.
  static String periodOf(ChoreRepeat repeat, DateTime now) {
    final day = switch (repeat) {
      ChoreRepeat.once => DateTime(2000),
      ChoreRepeat.daily => now,
      ChoreRepeat.weekly =>
        DateTime(now.year, now.month, now.day - (now.weekday - 1)),
    };
    return _day(day);
  }

  static void _record(
          Map<String, dynamic> child, int minutes, String text, DateTime at) =>
      (child['history'] as List).add({
        'minutes': minutes,
        'description': text,
        'date': at.toIso8601String()
      });

  /// Cierra un tiempo que ya se acabó, para que no consuma los minutos que se den después.
  static void _closeIfOver(Map<String, dynamic> child, DateTime now) {
    final end = _endsAt(child);
    if (end == null || end.isAfter(now)) return;
    _closeTimer(child, _used(child, now), end);
  }

  /// Los minutos cuentan para el día en que se empezaron.
  static void _closeTimer(Map<String, dynamic> child, int minutes, DateTime at) {
    final start = _startedAt(child)!;
    child['usageDayMinutes'] = _usedOn(child, start) + minutes;
    child['usageDay'] = _day(start);
    child['timerStartedAt'] = null;
    if (minutes > 0) _record(child, -minutes, _usedDescription, at);
  }

  static int _used(Map<String, dynamic> child, DateTime now) {
    final start = _startedAt(child);
    if (start == null) return 0;
    final end = _endsAt(child)!;
    return _minutesUsed(start, now.isBefore(end) ? now : end, _balance(child));
  }

  Future<void> _change(
      void Function(List<Map<String, dynamic>> children, DateTime now)
          change) async {
    final now = _clock();
    final children = load();
    for (final child in children) {
      _closeIfOver(child, now);
    }
    change(children, now);
    await _save(children);
  }

  static Map<String, dynamic> _find(
          List<Map<String, dynamic>> children, String id) =>
      children.where((c) => c['id'] == id).firstOrNull ??
      (throw CashActionException(tr('Ese perfil ya no existe.')));

  static (Map<String, dynamic>, Map<String, dynamic>) _findIn(
      List<Map<String, dynamic>> children, String list, String id) {
    for (final child in children) {
      for (final item in _list(child, list)) {
        if (item['id'] == id) return (child, item);
      }
    }
    throw CashActionException(tr('Esa tarea ya no existe.'));
  }

  static String _freeName(
      List<Map<String, dynamic>> children, String name, String? exceptId) {
    if (children.any((c) =>
        c['id'] != exceptId &&
        (c['name'] as String).toLowerCase() == name.toLowerCase())) {
      throw CashActionException(tr('Ya hay un perfil con ese nombre.'));
    }
    return name;
  }

  Future<void> addChild(String name) => _change((children, now) => children.add({
        'id': _id(),
        'name': _freeName(children, name, null),
        'timerStartedAt': null,
        'chores': <dynamic>[],
        'completions': <dynamic>[],
        'history': <dynamic>[],
      }));

  Future<void> renameChild(String id, String name) => _change((children, _) =>
      _find(children, id)['name'] = _freeName(children, name, id));

  Future<void> deleteChild(String id) =>
      _change((children, _) => children.removeWhere((c) => c['id'] == id));

  Future<void> addChore(List<String> childIds, String title, int minutes,
          ChoreRepeat repeat, {int days = everyDay}) =>
      _change((children, now) {
        for (final id in childIds) {
          (_find(children, id)['chores'] as List).add({
            'id': _id(),
            'title': title,
            'minutes': minutes,
            'repeat': repeat.index,
            'days': _daysOf(repeat, days),
            'createdAt': now.toIso8601String(),
          });
        }
      });

  Future<void> updateChore(
          String id, String title, int minutes, ChoreRepeat repeat,
          {int days = everyDay}) =>
      _change((children, _) => _findIn(children, 'chores', id).$2.addAll({
            'title': title,
            'minutes': minutes,
            'repeat': repeat.index,
            'days': _daysOf(repeat, days),
          }));

  static int _daysOf(ChoreRepeat repeat, int days) =>
      repeat == ChoreRepeat.daily ? days : everyDay;

  /// Las tareas guardadas por una versión anterior son de todos los días.
  static bool _isDue(Map<String, dynamic> chore, DateTime now) =>
      _includes(chore['days'] ?? everyDay, now);

  Future<void> deleteChore(String id) => _change((children, _) {
        final (child, _) = _findIn(children, 'chores', id);
        (child['chores'] as List).removeWhere((c) => c['id'] == id);
        (child['completions'] as List).removeWhere((c) => c['choreId'] == id);
      });

  static Map<String, dynamic>? _lastCompletion(
      Map<String, dynamic> child, Map<String, dynamic> chore, DateTime now) {
    final period = periodOf(ChoreRepeat.values[chore['repeat']], now);
    final all = _list(child, 'completions')
        .where((c) => c['choreId'] == chore['id'] && c['period'] == period);
    return all
            .where((c) => c['status'] != ChoreStatus.rejected.index)
            .firstOrNull ??
        all.lastOrNull;
  }

  Future<void> complete(String choreId, {required bool byChild}) =>
      _change((children, now) {
        final (child, chore) = _findIn(children, 'chores', choreId);
        if (!_isDue(chore, now)) {
          throw CashActionException(tr('Esta tarea no toca hoy.'));
        }
        final last = _lastCompletion(child, chore, now);
        if (last != null && last['status'] != ChoreStatus.rejected.index) {
          throw CashActionException(
              tr('Esta tarea ya está marcada como hecha.'));
        }
        (child['completions'] as List).add({
          'id': _id(),
          'choreId': choreId,
          'title': chore['title'],
          'minutes': chore['minutes'],
          'period': periodOf(ChoreRepeat.values[chore['repeat']], now),
          'status':
              (byChild ? ChoreStatus.pending : ChoreStatus.approved).index,
          'createdAt': now.toIso8601String(),
        });
        if (!byChild) _record(child, chore['minutes'], chore['title'], now);
      });

  Future<void> review(String id, {required bool approve}) =>
      _change((children, now) {
        final (child, item) = _findIn(children, 'completions', id);
        if (item['status'] != ChoreStatus.pending.index) {
          throw CashActionException(tr('Esta tarea ya fue revisada.'));
        }
        item['status'] =
            (approve ? ChoreStatus.approved : ChoreStatus.rejected).index;
        if (approve) _record(child, item['minutes'], item['title'], now);
      });

  Future<void> adjust(String childId, int minutes, String reason) =>
      _change((children, now) {
        final child = _find(children, childId);
        if (_balance(child) - _used(child, now) + minutes < 0) {
          throw CashActionException(tr('No tiene tantos minutos disponibles.'));
        }
        _record(
            child,
            minutes,
            reason.isNotEmpty
                ? reason
                : minutes > 0
                    ? 'Minutos extra'
                    : 'Minutos descontados',
            now);
      });

  Future<void> startTimer(String childId) => _change((children, now) {
        final child = _find(children, childId);
        if (child['timerStartedAt'] != null) return;
        if (_balance(child) <= 0) {
          throw CashActionException(tr('No quedan minutos disponibles.'));
        }
        final reason =
            UseLimits.fromJson(child).whyNot(now, _usedOn(child, now));
        if (reason != null) throw CashActionException(reason);
        child['timerStartedAt'] = now.toIso8601String();
      });

  Future<void> stopTimer(String childId) => _change((children, now) {
        final child = _find(children, childId);
        if (child['timerStartedAt'] == null) return;
        _closeTimer(child, _used(child, now), now);
      });

  /// Los límites también valen para los minutos que se están usando.
  Future<void> setLimits(String childId, UseLimits limits) =>
      _change((children, now) {
        final child = _find(children, childId);
        final used = _used(child, now);
        child.addAll(limits.toJson());
        final end = _endsAt(child);
        if (end == null || end.isAfter(now)) return;
        _closeTimer(child, used, now);
        // El horario nuevo puede dejar fuera el inicio, pero permitir el presente.
        if (limits
            .endFrom(now, _balance(child), _usedOn(child, now))
            .isAfter(now)) {
          child['timerStartedAt'] = now.toIso8601String();
        }
      });

  List<ChildProfile> profiles() {
    final now = _clock();
    return [
      for (final child in load()..forEach((c) => _closeIfOver(c, now)))
        ChildProfile(
          id: child['id'],
          name: child['name'],
          balanceMinutes: _balance(child),
          timerEndsAt: _endsAt(child),
          timerStartedAt: _startedAt(child),
          limits: UseLimits.fromJson(child),
          usedTodayMinutes: _usedOn(child, now),
          chores: [
            for (final c in _list(child, 'chores'))
              if (_shown(c, _lastCompletion(child, c, now), now)
                  case final Chore chore)
                chore
          ],
          requests: [
            for (final c in _list(child, 'completions'))
              if (c['status'] == ChoreStatus.pending.index)
                ChoreRequest(c['id'], c['title'], c['minutes'],
                    DateTime.parse(c['createdAt']))
          ],
          history: [
            for (final h in _list(child, 'history').reversed.take(50))
              ScreenTimeEntry(
                  h['minutes'], h['description'], DateTime.parse(h['date']))
          ],
        )
    ];
  }

  List<ChildWeek> weeks(String childId) {
    final now = _clock();
    final child = _find(load(), childId);
    _closeIfOver(child, now);
    final monday = now.day - (now.weekday - 1);
    // El tiempo que está usando cuenta hasta ahora.
    final inUse = _used(child, now);
    ChildDay day(DateTime date) {
      final day = _day(date);
      final minutes = [
        for (final h in _list(child, 'history'))
          if (_day(DateTime.parse(h['date'])) == day)
            (h['minutes'] as int, h['description'] == _usedDescription)
      ];
      int sum(bool Function(int minutes, bool isUse) where) => minutes
          .where((m) => where(m.$1, m.$2))
          .fold(0, (s, m) => s + m.$1.abs());
      return ChildDay(
        _list(child, 'completions')
            .where((c) =>
                c['status'] == ChoreStatus.approved.index &&
                _day(DateTime.parse(c['createdAt'])) == day)
            .length,
        sum((m, _) => m > 0),
        sum((m, isUse) => m < 0 && isUse) + (day == _day(now) ? inUse : 0),
        sum((m, isUse) => m < 0 && !isUse),
      );
    }

    return [
      for (var w = 0; w < 4; w++)
        ChildWeek(DateTime(now.year, now.month, monday - 7 * w), [
          for (var d = 0; d < 7; d++)
            day(DateTime(now.year, now.month, monday - 7 * w + d))
        ])
    ];
  }

  // Una tarea de una sola vez sale de la lista al día siguiente de hacerse.
  static Chore? _shown(Map<String, dynamic> chore, Map<String, dynamic>? last,
      DateTime now) {
    final repeat = ChoreRepeat.values[chore['repeat']];
    final status = last == null ? null : ChoreStatus.values[last['status']];
    if (repeat == ChoreRepeat.once &&
        status == ChoreStatus.approved &&
        DateTime.parse(last!['createdAt'])
            .isBefore(DateTime(now.year, now.month, now.day))) {
      return null;
    }
    return Chore(chore['id'], chore['title'], chore['minutes'], repeat,
        status: status,
        days: chore['days'] ?? everyDay,
        isDueToday: _isDue(chore, now));
  }

  /// Como lo recibe el servidor al copiar los datos de este dispositivo.
  List<Map<String, dynamic>> forServer() {
    String utc(String date) => DateTime.parse(date).toUtc().toIso8601String();
    return [
      for (final child in load())
        {
          'name': child['name'],
          'timerStartedAt': child['timerStartedAt'] == null
              ? null
              : utc(child['timerStartedAt']),
          ...UseLimits.fromJson(child).toJson(),
          'usageDay': child['usageDay'],
          'usageDayMinutes': child['usageDayMinutes'] ?? 0,
          'chores': [
            for (final c in _list(child, 'chores'))
              {...c, 'createdAt': utc(c['createdAt'])}
          ],
          'completions': [
            for (final c in _list(child, 'completions'))
              {...c, 'createdAt': utc(c['createdAt'])}
          ],
          'history': [
            for (final h in _list(child, 'history'))
              {...h, 'date': utc(h['date'])}
          ],
        }
    ];
  }
}

// ============================================================================
// EL DISPOSITIVO DE UN HIJO O HIJA
// ============================================================================
/// Con [token] habla con el servidor. Con [email] usa las tareas guardadas en este dispositivo.
class ChildDevice {
  static const _key = 'cash_child_device_v1';
  static const _snapshotKey = 'cash_child_snapshot_v1';
  final String childId;
  final String name;
  final String? token;
  final String? email;
  const ChildDevice(this.childId, this.name, {this.token, this.email});

  static ChildDevice? load() {
    final raw = globalPrefs.getString(_key);
    if (raw == null) return null;
    final j = jsonDecode(raw) as Map<String, dynamic>;
    return ChildDevice(j['childId'], j['name'],
        token: j['token'], email: j['email']);
  }

  Future<void> save() => globalPrefs.setString(
      _key,
      jsonEncode(
          {'childId': childId, 'name': name, 'token': token, 'email': email}));

  static Future<void> clear() async {
    await globalPrefs.remove(_key);
    await globalPrefs.remove(_snapshotKey);
  }

  static Future<ChildDevice> link(ApiClient api, String code) async {
    final j = await api.post('/api/auth/child', {'code': code});
    final device = ChildDevice(j['childId'], j['name'], token: j['token']);
    await device.save();
    return device;
  }
}

final childDeviceProvider =
    StateProvider<ChildDevice?>((ref) => ChildDevice.load());

/// Tiene [ApiClient] solo si el dispositivo está vinculado a un servidor.
final childDeviceActionsProvider =
    Provider.family<ChildDeviceActions, ChildDevice>((ref, device) =>
        ChildDeviceActions(device,
            api: device.token == null
                ? null
                : ApiClient(
                    baseUrl: AppConfig.apiUrl,
                    token: () => device.token,
                    onSlow: (isSlow) =>
                        ref.read(slowServerProvider.notifier).state = isSlow)));

/// Lo que puede hacer un hijo o hija: ver sus tareas, marcarlas y usar sus minutos.
class ChildDeviceActions {
  final ChildDevice device;
  final ApiClient? _api;
  ChildDeviceActions(this.device, {ApiClient? api}) : _api = api;

  LocalChores get _store => LocalChores(device.email!);

  Future<ChildProfile> load() async {
    final api = _api;
    if (api == null) {
      return _store.profiles().where((c) => c.id == device.childId).firstOrNull ??
          (throw CashActionException(tr('Ese perfil ya no existe.'),
              sessionExpired: true));
    }
    final data = await api.get('/api/child');
    final now = DateTime.now();
    await globalPrefs.setString(ChildDevice._snapshotKey,
        jsonEncode({'savedAt': now.toIso8601String(), 'data': data}));
    return ChildProfile.fromServer(data, now);
  }

  /// Lo último que respondió el servidor, para abrir la app sin conexión.
  ChildProfile? lastSeen() {
    final raw = globalPrefs.getString(ChildDevice._snapshotKey);
    if (raw == null || _api == null) return null;
    final j = jsonDecode(raw);
    return ChildProfile.fromServer(j['data'], DateTime.parse(j['savedAt']));
  }

  Future<void> markDone(Chore chore) => _api == null
      ? _store.complete(chore.id, byChild: true)
      : _api.post('/api/child/chores/${chore.id}/done', {});
  Future<void> startTimer() => _api == null
      ? _store.startTimer(device.childId)
      : _api.post('/api/child/timer/start', {});
  Future<void> stopTimer() async {
    if (_api == null) return _store.stopTimer(device.childId);
    await _api.post('/api/child/timer/stop', {});
    // Lo guardado todavía dice que está usando su tiempo.
    await globalPrefs.remove(ChildDevice._snapshotKey);
  }
}
