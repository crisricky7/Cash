import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import 'account_dialogs.dart';
import 'common_widgets.dart';
import 'household_actions.dart';
import 'language.dart';
import 'money.dart';
import 'offline.dart';
import 'providers.dart';
import 'reminders.dart';
import 'theme.dart';
import 'upkeep.dart';

final _day = DateFormat('dd/MM/yyyy');

/// Cuándo toca o vence [item], dicho desde [now].
String upkeepWhen(UpkeepItem item, DateTime now) {
  final days = item.daysFrom(now);
  if (days == null) return tr('Hecho');
  final date = _day.format(item.dueDate!);
  if (item.isExpiry) {
    return switch (days) {
      < 0 => tr('Venció el {}', [date]),
      0 => tr('Vence hoy'),
      1 => tr('Vence mañana'),
      <= 60 => tr('Vence en {} días', [days]),
      _ => tr('Vence el {}', [date]),
    };
  }
  return switch (days) {
    < 0 => tr('Tocaba el {}', [date]),
    0 => tr('Toca hoy'),
    1 => tr('Toca mañana'),
    <= 60 => tr('Toca en {} días', [days]),
    _ => tr('Toca el {}', [date]),
  };
}

String _everyText(int months) => switch (months) {
      0 => tr('No se repite'),
      1 => tr('Cada mes'),
      12 => tr('Cada año'),
      _ when months % 12 == 0 => tr('Cada {} años', [months ~/ 12]),
      _ => tr('Cada {} meses', [months]),
    };

String _noticeText(int days) => switch (days) {
      0 => tr('Solo ese día'),
      1 => tr('1 día antes'),
      _ => tr('{} días antes', [days]),
    };

IconData _iconOf(UpkeepItem item) =>
    item.isExpiry ? Icons.event_busy_outlined : Icons.handyman_outlined;

void openUpkeep(BuildContext context) => Navigator.of(context)
    .push(MaterialPageRoute<void>(builder: (_) => const UpkeepPage()));

/// El acceso desde Hoy, con lo que ya pide atención.
class UpkeepCard extends ConsumerWidget {
  const UpkeepCard({super.key});

  static const _shown = 3;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = ref.watch(todayProvider);
    final items = ref.watch(upkeepProvider).where((i) => !i.isFinished);
    final urgent = items.where((i) => i.needsAttention(now)).toList();
    final next = items.firstOrNull;
    return Card(
      margin: const EdgeInsets.only(top: 16),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          ListTile(
            // Con letras grandes, el título necesita todo el ancho.
            leading: hasLargeText(context)
                ? null
                : Icon(Icons.handyman_outlined, color: context.scheme.primary),
            title: Text(tr('Mantenimiento y vencimientos'),
                style:
                    const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
            subtitle: Text(next == null
                ? tr('Anota lo que se repite o vence en casa')
                : urgent.isEmpty
                    ? '${next.title} • ${upkeepWhen(next, now)}'
                    : tr('{} por atender', [urgent.length])),
            trailing: hasLargeText(context)
                ? null
                : const Icon(Icons.chevron_right),
            onTap: () => openUpkeep(context),
          ),
          for (final item in urgent.take(_shown))
            ListTile(
              dense: true,
              leading: Icon(
                  item.daysFrom(now)! < 0 ? Icons.error_outline : _iconOf(item),
                  color:
                      item.daysFrom(now)! < 0 ? context.scheme.error : null),
              title:
                  Text(item.title, maxLines: 1, overflow: TextOverflow.ellipsis),
              subtitle: Text(upkeepWhen(item, now)),
              onTap: () => openUpkeep(context),
            ),
        ],
      ),
    );
  }
}

class UpkeepPage extends ConsumerWidget {
  const UpkeepPage({super.key});

  void _openForm(BuildContext context, {UpkeepItem? item, UpkeepIdea? idea}) =>
      showAdaptiveSheetOrDialog(
          context: context, child: _UpkeepForm(item: item, idea: idea));

  Future<void> _delete(
      BuildContext context, WidgetRef ref, UpkeepItem item) async {
    final sure = await confirmAction(context,
        title: tr('Eliminar'),
        message: tr('¿Eliminar {}? Los gastos que anotaste se quedan.', [item.title]),
        action: tr('Eliminar'));
    if (!sure || !context.mounted) return;
    await runAction(
        context, () => ref.read(upkeepActionsProvider).delete(item));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Si la sesión se cierra, esta página no debe quedar encima de la entrada.
    ref.listen(authSessionProvider, (_, user) {
      if (user == null) {
        Navigator.of(context).popUntil((route) => route.isFirst);
      }
    });
    final now = ref.watch(todayProvider);
    final items = ref.watch(upkeepProvider);
    final error = ref.watch(syncStatusProvider).error;
    final active = items.where((i) => !i.isFinished);
    final names = {for (final i in items) i.title.toLowerCase()};
    final ideas =
        upkeepIdeas.where((i) => !names.contains(i.title.toLowerCase()));

    Widget card(UpkeepItem item) => _UpkeepTile(item,
        now: now,
        onEdit: () => _openForm(context, item: item),
        onDelete: () => _delete(context, ref, item));

    return Scaffold(
      appBar: AppBar(title: Text(tr('Mantenimiento y vencimientos'))),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 700),
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              if (error != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Text(trFilled(error),
                      style: TextStyle(color: context.scheme.error)),
                ),
              if (active.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 24),
                  child: Text(
                      tr('Anota lo que hay que hacer cada cierto tiempo en casa, y los documentos, seguros o garantías que vencen.'),
                      textAlign: TextAlign.center),
                ),
              for (final (title, group) in [
                (tr('Por atender'), active.where((i) => i.needsAttention(now))),
                (tr('Más adelante'), active.where((i) => !i.needsAttention(now))),
                (tr('Ya hecho'), items.where((i) => i.isFinished)),
              ])
                if (group.isNotEmpty) ...[
                  Padding(
                    padding: const EdgeInsets.only(top: 4, bottom: 8),
                    child: Text(title,
                        style: const TextStyle(
                            fontSize: 17, fontWeight: FontWeight.bold)),
                  ),
                  for (final item in group) card(item),
                  const SizedBox(height: 8),
                ],
              const RemindersSwitch(),
              for (final (title, kind) in [
                (tr('Ideas de mantenimiento'), UpkeepKind.maintenance),
                (tr('Ideas de vencimientos'), UpkeepKind.expiry),
              ])
                if (ideas.any((i) => i.kind == kind))
                  Card(
                    margin: const EdgeInsets.only(bottom: 8),
                    clipBehavior: Clip.antiAlias,
                    child: ExpansionTile(
                      shape: const Border(),
                      title: Text(title,
                          style: const TextStyle(fontWeight: FontWeight.bold)),
                      children: [
                        for (final idea in ideas.where((i) => i.kind == kind))
                          ListTile(
                            leading: const Icon(Icons.add),
                            title: Text(idea.title),
                            subtitle: idea.everyMonths == 0
                                ? null
                                : Text(_everyText(idea.everyMonths)),
                            onTap: () => _openForm(context, idea: idea),
                          ),
                      ],
                    ),
                  ),
            ],
          ),
        ),
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: FilledButton.icon(
            style: FilledButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 14)),
            onPressed: () => _openForm(context),
            icon: const Icon(Icons.add),
            label: Text(tr('Agregar')),
          ),
        ),
      ),
    );
  }
}

class _UpkeepTile extends StatelessWidget {
  final UpkeepItem item;
  final DateTime now;
  final VoidCallback onEdit, onDelete;
  const _UpkeepTile(this.item,
      {required this.now, required this.onEdit, required this.onDelete});

  @override
  Widget build(BuildContext context) {
    final isLate = (item.daysFrom(now) ?? 0) < 0;
    final details = [
      if (item.everyMonths > 0) _everyText(item.everyMonths),
      if (item.lastDoneOn != null)
        tr('Última vez: {}', [_day.format(item.lastDoneOn!)]),
    ].join(' • ');
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ListTile(
            leading: Icon(item.isFinished ? Icons.check_circle_outline : _iconOf(item),
                color: item.isFinished
                    ? context.cashColors.done
                    : context.scheme.primary),
            title: Text(item.title,
                style: const TextStyle(fontWeight: FontWeight.w600)),
            subtitle: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (!item.isFinished)
                  Text(upkeepWhen(item, now),
                      style: TextStyle(
                          fontWeight: FontWeight.w600,
                          color: isLate
                              ? context.scheme.error
                              : item.needsAttention(now)
                                  ? context.cashColors.waiting
                                  : null)),
                if (details.isNotEmpty) Text(details),
                if (item.note.isNotEmpty) Text(item.note),
              ],
            ),
            trailing: EditMenu(onEdit: onEdit, onDelete: onDelete),
          ),
          if (!item.isFinished)
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 12, 8),
                child: TextButton.icon(
                  onPressed: () => showAdaptiveSheetOrDialog(
                      context: context, child: _CompleteForm(item)),
                  icon: Icon(item.isExpiry ? Icons.autorenew : Icons.check),
                  label: Text(item.isExpiry ? tr('Renovar') : tr('Ya se hizo')),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Una fecha que puede ser futura. No se supone ninguna: la elige la persona.
class _DayField extends StatelessWidget {
  final String label;
  final DateTime? value;
  final ValueChanged<DateTime> onChanged;
  const _DayField(
      {required this.label, required this.value, required this.onChanged});

  Future<void> _pick(BuildContext context) async {
    final today = DateUtils.dateOnly(DateTime.now());
    final picked = await showDatePicker(
      context: context,
      initialDate: value ?? today,
      // Algo puede haber vencido hace tiempo.
      firstDate: DateTime(2000),
      lastDate: DateTime(today.year + 40),
    );
    if (picked != null) onChanged(picked);
  }

  @override
  Widget build(BuildContext context) => OutlinedButton.icon(
        style: OutlinedButton.styleFrom(
            padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 16)),
        onPressed: () => _pick(context),
        icon: const Icon(Icons.event, size: 18),
        label: Text(value == null
            ? tr('{}: elegir fecha', [label])
            : '$label: ${_day.format(value!)}'),
      );
}

class _FormError extends StatelessWidget {
  final String? error;
  const _FormError(this.error);
  @override
  Widget build(BuildContext context) => error == null
      ? const SizedBox(height: 20)
      : Semantics(
          liveRegion: true,
          child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child:
                  Text(error!, style: TextStyle(color: context.scheme.error))));
}

/// Agrega uno, desde cero o desde una idea, o corrige [item].
class _UpkeepForm extends ConsumerStatefulWidget {
  final UpkeepItem? item;
  final UpkeepIdea? idea;
  const _UpkeepForm({this.item, this.idea});
  @override
  ConsumerState<_UpkeepForm> createState() => _UpkeepFormState();
}

class _UpkeepFormState extends ConsumerState<_UpkeepForm> {
  static const _frequencies = [0, 1, 2, 3, 4, 6, 12, 24, 36, 60, 120];
  static const _notices = [0, 1, 3, 7, 15, 30, 60, 90];

  // Si se corta la conexión y la persona vuelve a guardar, es el mismo.
  late final _id = widget.item?.id ?? newMovementId();
  late final _titleCtrl =
      TextEditingController(text: widget.item?.title ?? widget.idea?.title);
  late final _noteCtrl = TextEditingController(text: widget.item?.note);
  late var _kind =
      widget.item?.kind ?? widget.idea?.kind ?? UpkeepKind.maintenance;
  late var _dueDate = widget.item?.dueDate;
  late var _everyMonths =
      widget.item?.everyMonths ?? widget.idea?.everyMonths ?? 0;
  late var _noticeDays = widget.item?.noticeDays ?? widget.idea?.noticeDays ?? 7;
  String? _error;

  @override
  void dispose() {
    _titleCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final title = _titleCtrl.text.trim();
    final isFinished = widget.item?.isFinished ?? false;
    if (title.isEmpty || (_dueDate == null && !isFinished)) {
      setState(() => _error = tr('Escribe un nombre y elige la fecha.'));
      return;
    }
    final item = UpkeepItem(_id, title, _kind,
        dueDate: _dueDate,
        everyMonths: _everyMonths,
        noticeDays: _noticeDays,
        note: _noteCtrl.text.trim(),
        lastDoneOn: widget.item?.lastDoneOn);
    final actions = ref.read(upkeepActionsProvider);
    final saved = await runAction(context,
        () => widget.item == null ? actions.add(item) : actions.update(item));
    if (saved && mounted) Navigator.pop(context);
  }

  Widget _choice(String label, int value, List<int> options,
          String Function(int) name, ValueChanged<int> onChanged) =>
      DropdownButtonFormField<int>(
        initialValue: value,
        isExpanded: true,
        decoration: InputDecoration(labelText: label),
        items: [
          for (final n in ({...options, value}.toList()..sort()))
            DropdownMenuItem(value: n, child: Text(name(n)))
        ],
        onChanged: (v) => setState(() => onChanged(v!)),
      );

  @override
  Widget build(BuildContext context) {
    final isExpiry = _kind == UpkeepKind.expiry;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
            widget.item == null
                ? tr('Agregar mantenimiento o vencimiento')
                : tr('Editar'),
            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
        const SizedBox(height: 14),
        SegmentedButton<UpkeepKind>(
          direction: segmentDirection(context),
          showSelectedIcon: false,
          segments: [
            ButtonSegment(
                value: UpkeepKind.maintenance, label: Text(tr('Hay que hacerlo'))),
            ButtonSegment(value: UpkeepKind.expiry, label: Text(tr('Tiene vencimiento'))),
          ],
          selected: {_kind},
          onSelectionChanged: (s) => setState(() => _kind = s.first),
        ),
        const SizedBox(height: 12),
        TextField(
            controller: _titleCtrl,
            maxLength: 100,
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(
                labelText: tr('Nombre'),
                hintText: isExpiry
                    ? tr('Ej. Pasaporte de Ana')
                    : tr('Ej. Cambiar el filtro de agua'),
                counterText: '')),
        const SizedBox(height: 12),
        _DayField(
            label: isExpiry ? tr('Vence el día') : tr('Próxima vez'),
            value: _dueDate,
            onChanged: (d) => setState(() => _dueDate = d)),
        const SizedBox(height: 16),
        _choice(isExpiry ? tr('Se renueva') : tr('Se repite'), _everyMonths,
            _frequencies,
            (n) => isExpiry && n == 0 ? tr('Sin un plazo fijo') : _everyText(n), (v) => _everyMonths = v),
        const SizedBox(height: 12),
        _choice(tr('Avisar'), _noticeDays, _notices, _noticeText,
            (v) => _noticeDays = v),
        const SizedBox(height: 12),
        TextField(
            controller: _noteCtrl,
            maxLength: 300,
            maxLines: null,
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(
                labelText: tr('Nota (opcional)'),
                hintText: tr('Ej. quién lo hace o dónde está la factura'),
                counterText: '')),
        _FormError(_error),
        SaveButton(onPressed: _save, label: tr('Guardar')),
      ],
    );
  }
}

/// Marca [item] como hecho o renovado, con su próxima fecha y, si costó algo, su gasto.
class _CompleteForm extends ConsumerStatefulWidget {
  final UpkeepItem item;
  const _CompleteForm(this.item);
  @override
  ConsumerState<_CompleteForm> createState() => _CompleteFormState();
}

class _CompleteFormState extends ConsumerState<_CompleteForm> {
  // Si se corta la conexión y la persona vuelve a guardar, es el mismo gasto.
  final _movementId = newMovementId();
  final _costCtrl = TextEditingController();
  late DateTime _doneOn = ref.read(clockProvider)();
  late DateTime? _next = widget.item.nextAfter(DateUtils.dateOnly(_doneOn));
  bool _nextIsChosen = false;
  String? _account;
  String? _category;
  String? _error;

  bool get _asksNext => widget.item.isExpiry || widget.item.everyMonths > 0;

  @override
  void dispose() {
    _costCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final text = _costCtrl.text.trim();
    final amount = text.isEmpty ? null : parseAmount(text);
    final doneOn = DateUtils.dateOnly(_doneOn);
    final error = text.isNotEmpty && (amount == null || amount <= 0)
        ? tr('Escribe un costo válido, o déjalo vacío.')
        : amount != null && (_account == null || _category == null)
            ? tr('Para anotar el costo hacen falta una cuenta y una categoría.')
            : _asksNext && _next == null
                ? tr('Elige la nueva fecha.')
                : _next != null && !_next!.isAfter(doneOn)
                    ? tr('La próxima fecha debe ser posterior a la fecha en que se hizo.')
                    : null;
    setState(() => _error = error);
    if (error != null) return;
    final saved = await runAction(
        context,
        () => ref.read(upkeepActionsProvider).complete(
            _movementId, widget.item, doneOn, _asksNext ? _next : null,
            cost: amount == null
                ? null
                : (amount: amount, account: _account!, category: _category!)));
    if (saved && mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final accounts = ref.watch(moneyAccountsProvider);
    final categories =
        ref.watch(categoriesProvider).where((c) => c.type == 2).toList();
    _account ??= accounts.firstOrNull?.name;
    _category ??= (SmartInputParser.suggestCategory(item.title, categories, 2) ??
            categories.firstOrNull)
        ?.name;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(item.title,
            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
        const SizedBox(height: 14),
        Text(item.isExpiry ? tr('¿Cuándo se renovó?') : tr('¿Cuándo se hizo?')),
        const SizedBox(height: 6),
        DateButton(
            date: _doneOn,
            onChanged: (d) => setState(() {
                  _doneOn = d;
                  if (!_nextIsChosen) {
                    _next = item.nextAfter(DateUtils.dateOnly(d));
                  }
                })),
        if (_asksNext) ...[
          const SizedBox(height: 12),
          _DayField(
              label: item.isExpiry ? tr('Ahora vence el') : tr('Próxima vez'),
              value: _next,
              onChanged: (d) => setState(() {
                    _next = d;
                    _nextIsChosen = true;
                  })),
        ],
        const SizedBox(height: 16),
        TextField(
            controller: _costCtrl,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
                labelText: tr('Costo en USD (opcional)'),
                helperText: tr('Se anota como gasto.'),
                prefixIcon: const Icon(Icons.attach_money))),
        if (_costCtrl.text.trim().isNotEmpty) ...[
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            initialValue: _account,
            isExpanded: true,
            decoration: InputDecoration(labelText: tr('Pagar desde')),
            items: [
              for (final a in accounts)
                DropdownMenuItem(
                    value: a.name,
                    child: Text(
                        '${trFilled(a.name)} (${currency.format(a.balance)})',
                        overflow: TextOverflow.ellipsis))
            ],
            onChanged: (v) => setState(() => _account = v),
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            initialValue: _category,
            isExpanded: true,
            decoration: InputDecoration(labelText: tr('Categoría')),
            items: [
              for (final c in categories)
                DropdownMenuItem(
                    value: c.name,
                    child:
                        Text(trFilled(c.name), overflow: TextOverflow.ellipsis))
            ],
            onChanged: (v) => setState(() => _category = v),
          ),
        ],
        _FormError(_error),
        SaveButton(onPressed: _save, label: tr('Guardar')),
      ],
    );
  }
}
