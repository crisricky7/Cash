import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import 'account_dialogs.dart';
import 'api_client.dart';
import 'app_name.dart';
import 'child_weeks_view.dart';
import 'chores.dart';
import 'device_lock.dart';
import 'device_lock_view.dart';
import 'household_actions.dart';
import 'common_widgets.dart';
import 'language.dart';
import 'providers.dart';
import 'reminders.dart';
import 'storage.dart';
import 'theme.dart';
import 'updates.dart';

// ============================================================================
// PESTAÑA DE TAREAS, PARA MADRES Y PADRES
// ============================================================================
class ChoresView extends ConsumerStatefulWidget {
  const ChoresView({super.key});
  @override
  ConsumerState<ChoresView> createState() => _ChoresViewState();
}

class _ChoresViewState extends ConsumerState<ChoresView> {
  Timer? _ticker;
  int _minute = DateTime.now().minute;

  @override
  void initState() {
    super.initState();
    // En el dispositivo, las tareas de cada día vuelven a empezar sin que nadie las actualice.
    if (!AppConfig.isShared) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) ref.read(choreActionsProvider).refresh();
      });
    }
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      final minute = DateTime.now().minute;
      if (!AppConfig.isShared && minute != _minute) {
        // Puede que haya empezado otro día.
        _minute = minute;
        ref.read(choreActionsProvider).refresh();
      }
      if (ref.read(childrenProvider).any((c) => c.timerEndsAt != null)) {
        setState(() {});
      }
    });
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final children = ref.watch(childrenProvider);
    final actions = ref.read(choreActionsProvider);
    final requests = [
      for (final child in children)
        for (final request in child.requests) (child, request)
    ]..sort((a, b) => a.$2.createdAt.compareTo(b.$2.createdAt));

    if (children.isEmpty) {
      return Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            children: [
              const Icon(Icons.task_alt, size: 56),
              const SizedBox(height: 12),
              Text(tr('Tareas que dan tiempo de uso'),
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
              const SizedBox(height: 8),
              Text(
                  tr('Agrega a tus hijos o hijas, crea sus tareas y decide cuántos minutos gana cada una. Los minutos cuentan cuando tú apruebas.'),
                  textAlign: TextAlign.center),
              const SizedBox(height: 20),
              FilledButton.icon(
                onPressed: () => _editChild(context, ref),
                icon: const Icon(Icons.add),
                label: Text(tr('Agregar hijo/a')),
              ),
            ],
          ),
        ),
      );
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            FilledButton.icon(
              onPressed: () => showAdaptiveSheetOrDialog(
                  context: context, child: const ChoreForm()),
              icon: const Icon(Icons.add_task),
              label: Text(tr('Nueva tarea')),
            ),
            OutlinedButton.icon(
              onPressed: () => showAdaptiveSheetOrDialog(
                  context: context, child: const ChoreIdeasForm()),
              icon: const Icon(Icons.lightbulb_outline),
              label: Text(tr('Ideas de tareas')),
            ),
            OutlinedButton.icon(
              onPressed: () => _editChild(context, ref),
              icon: const Icon(Icons.person_add_alt_1),
              label: Text(tr('Agregar hijo/a')),
            ),
          ],
        ),
        if (requests.isNotEmpty) ...[
          const SizedBox(height: 18),
          Text(tr('Por aprobar ({})', [requests.length]),
              style:
                  const TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          for (final (child, request) in requests)
            Card(
              key: ValueKey(request.id),
              color: Theme.of(context).colorScheme.secondaryContainer,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('${child.name}: ${request.title}',
                        style: const TextStyle(fontWeight: FontWeight.bold)),
                    Text(
                        '${DateFormat('dd/MM, HH:mm').format(request.createdAt)} • ${minutesLabel(request.minutes)}'),
                    OverflowBar(
                      alignment: MainAxisAlignment.end,
                      spacing: 8,
                      children: [
                        _ActionButton(
                            label: tr('Falta terminarla'),
                            isMain: false,
                            onPressed: () =>
                                actions.review(request, approve: false)),
                        _ActionButton(
                            label: tr('Aprobar'),
                            onPressed: () =>
                                actions.review(request, approve: true)),
                      ],
                    ),
                  ],
                ),
              ),
            ),
        ],
        const SizedBox(height: 18),
        for (final child in children) ...[
          _ChildCard(key: ValueKey(child.id), child: child),
          const SizedBox(height: 12),
        ],
        const ChoreReminderSwitch(),
      ],
    );
  }
}

/// Botón que ejecuta una acción una sola vez y muestra el error, si lo hay.
class _ActionButton extends StatefulWidget {
  final String label;
  final bool isMain;
  final Future<void> Function() onPressed;
  const _ActionButton(
      {required this.label, required this.onPressed, this.isMain = true});
  @override
  State<_ActionButton> createState() => _ActionButtonState();
}

class _ActionButtonState extends State<_ActionButton> {
  bool _busy = false;

  Future<void> _press() async {
    setState(() => _busy = true);
    await runAction(context, widget.onPressed);
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) => widget.isMain
      ? FilledButton(
          onPressed: _busy ? null : _press, child: Text(widget.label))
      : TextButton(onPressed: _busy ? null : _press, child: Text(widget.label));
}

Future<void> _editChild(BuildContext context, WidgetRef ref,
        [ChildProfile? child]) =>
    showDialog<void>(
      context: context,
      // Al tocar fuera para cerrar el teclado se perdería lo escrito.
      barrierDismissible: false,
      builder: (_) => _TextDialog(
        title: child == null ? tr('Agregar hijo/a') : tr('Cambiar nombre'),
        label: tr('Nombre'),
        initial: child?.name ?? '',
        button: tr('Guardar'),
        onSave: (name) {
          final actions = ref.read(choreActionsProvider);
          return child == null
              ? actions.addChild(name)
              : actions.renameChild(child, name);
        },
      ),
    );

/// Pide un texto y lo guarda. El error se ve junto al campo.
class _TextDialog extends StatefulWidget {
  final String title, label, button, initial;
  final String? message;
  final TextCapitalization capitalization;
  final Future<void> Function(String text) onSave;
  const _TextDialog(
      {required this.title,
      required this.label,
      required this.button,
      required this.onSave,
      this.initial = '',
      this.message,
      this.capitalization = TextCapitalization.words});
  @override
  State<_TextDialog> createState() => _TextDialogState();
}

class _TextDialogState extends State<_TextDialog> {
  late final _ctrl = TextEditingController(text: widget.initial);
  final _saveButton = GlobalKey<SaveButtonState>();
  String? _error;

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final text = _ctrl.text.trim();
    if (text.isEmpty) {
      setState(() => _error = tr('Completa este dato.'));
      return;
    }
    try {
      await widget.onSave(text);
      if (mounted) Navigator.pop(context);
    } on CashActionException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(widget.title),
        scrollable: true,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (widget.message != null) ...[
              Text(widget.message!),
              const SizedBox(height: 14),
            ],
            TextField(
              controller: _ctrl,
              autofocus: true,
              textCapitalization: widget.capitalization,
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => _saveButton.currentState?.press(),
              decoration: InputDecoration(
                  labelText: widget.label,
                  errorText: _error,
                  errorMaxLines: 3),
            ),
            const SlowServerNote(),
          ],
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(tr('Cancelar'))),
          SaveButton(
              key: _saveButton, onPressed: _save, label: widget.button),
        ],
      );
}

class _ChildCard extends ConsumerWidget {
  final ChildProfile child;
  const _ChildCard({super.key, required this.child});

  Future<void> _onMenu(BuildContext context, WidgetRef ref, String option) async {
    final actions = ref.read(choreActionsProvider);
    switch (option) {
      case 'minutes':
        await showAdaptiveSheetOrDialog(
            context: context, child: _MinutesForm(child: child));
      case 'limits':
        await showAdaptiveSheetOrDialog(
            context: context, child: _LimitsForm(child: child));
      case 'weeks':
        await showAdaptiveSheetOrDialog(
            context: context, child: ChildWeeksView(child: child));
      case 'history':
        await showAdaptiveSheetOrDialog(
            context: context, child: _History(child: child));
      case 'rename':
        await _editChild(context, ref, child);
      case 'link' when !AppConfig.isShared:
        await showDialog<void>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: Text(tr('Vincular su dispositivo')),
            scrollable: true,
            content: Text(tr(
                'Todavía no se puede: {} guarda todo solo en este dispositivo. Mientras tanto, {} puede ver aquí sus tareas y sus minutos con "Pasarle este dispositivo".',
                [appName, child.name])),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: Text(tr('Entendido'))),
            ],
          ),
        );
      case 'link':
        String? code;
        if (await runAction(
                context, () async => code = await actions.linkCode(child)) &&
            context.mounted) {
          await _showLinkCode(context, child, code!);
        }
      case 'unlink':
        if (await confirmAction(context,
                title: tr('Desvincular dispositivos'),
                message:
                    tr('Los dispositivos de {} dejarán de mostrar sus tareas. Si tenían el bloqueo activo, se quita cuando abran {} con conexión.', [child.name, appName]),
                action: tr('Desvincular')) &&
            context.mounted) {
          await runAction(context, () => actions.unlinkDevices(child));
        }
      case 'hand':
        await _handOver(context, ref);
      case 'delete':
        if (await confirmAction(context,
                title: tr('Eliminar a {}', [child.name]),
                message:
                    tr('Se borran sus tareas, sus minutos y su historial. No se puede deshacer.'),
                action: tr('Eliminar')) &&
            context.mounted) {
          await runAction(context, () => actions.deleteChild(child));
        }
    }
  }

  Future<void> _handOver(BuildContext context, WidgetRef ref) async {
    final email = ref.read(authSessionProvider)?.email;
    if (email == null ||
        !await confirmAction(context,
            title: tr('Pasar el dispositivo a {}', [child.name]),
            message:
                tr('Solo verá sus tareas y sus minutos. Para volver a tu cuenta hace falta tu contraseña.'),
            action: tr('Continuar'))) {
      return;
    }
    final device = ChildDevice(child.id, child.name, email: email);
    await device.save();
    ref.read(childDeviceProvider.notifier).state = device;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final actions = ref.read(choreActionsProvider);
    final now = DateTime.now();
    final using = child.isUsingTime(now);
    final left = child.available(now);
    // Los límites del fin de semana ocupan dos líneas más.
    final below = hasLargeText(context) || child.limits.weekend != null;
    final timerButton = using
        ? _ActionButton(
            label: tr('Parar'),
            isMain: false,
            onPressed: () => actions.stopTimer(child))
        : left > Duration.zero
            ? _ActionButton(
                label: tr('Usar tiempo'),
                isMain: false,
                onPressed: () => actions.startTimer(child))
            : null;

    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                CircleAvatar(child: Text(initialOf(child.name))),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(child.name,
                          style: const TextStyle(
                              fontSize: 17, fontWeight: FontWeight.bold)),
                      Text(using
                          ? tr('Usando su tiempo: quedan {}', [countdownLabel(left)])
                          : tr('{} disponibles', [minutesLabel(left.inMinutes)])),
                      if (!child.limits.isEmpty)
                        Text(child.limits.label,
                            style: TextStyle(
                                fontSize: 13,
                                color: context.scheme.onSurfaceVariant)),
                      if (timerButton != null && below) timerButton,
                    ],
                  ),
                ),
                if (timerButton != null && !below) timerButton,
                PopupMenuButton<String>(
                  tooltip: tr('Opciones de {}', [child.name]),
                  onSelected: (o) => _onMenu(context, ref, o),
                  itemBuilder: (_) => [
                    PopupMenuItem(
                        value: 'minutes', child: Text(tr('Dar o quitar minutos'))),
                    PopupMenuItem(
                        value: 'limits', child: Text(tr('Límites de uso'))),
                    PopupMenuItem(
                        value: 'weeks', child: Text(tr('Resumen semanal'))),
                    PopupMenuItem(
                        value: 'history', child: Text(tr('Ver historial'))),
                    PopupMenuItem(
                        value: 'link', child: Text(tr('Vincular su dispositivo'))),
                    if (AppConfig.isShared) ...[
                      if (child.hasLinkedDevice)
                        PopupMenuItem(
                            value: 'unlink',
                            child: Text(tr('Desvincular dispositivos'))),
                    ] else
                      PopupMenuItem(
                          value: 'hand',
                          child: Text(tr('Pasarle este dispositivo'))),
                    PopupMenuItem(
                        value: 'rename', child: Text(tr('Cambiar nombre'))),
                    PopupMenuItem(
                        value: 'delete', child: Text(tr('Eliminar'))),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 8),
            if (child.chores.isEmpty) ...[
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(tr('Todavía no tiene tareas.'),
                    style: TextStyle(color: context.scheme.onSurfaceVariant)),
              ),
              TextButton.icon(
                onPressed: () => showAdaptiveSheetOrDialog(
                    context: context, child: ChoreIdeasForm(child: child)),
                icon: const Icon(Icons.lightbulb_outline),
                label: Text(tr('Elegir de una lista')),
              ),
            ],
            for (final chore in child.chores)
              ItemTile(
                key: ValueKey(chore.id),
                contentPadding: EdgeInsets.zero,
                leading: chore.isForToday
                    ? _StatusIcon(chore.status)
                    : const Icon(Icons.event_outlined),
                title: Text(chore.title),
                subtitle: Text(
                    '${minutesLabel(chore.minutes)} • ${chore.repeatLabel}${switch (chore.status) {
                  ChoreStatus.pending => tr(' • Por aprobar'),
                  ChoreStatus.approved => tr(' • Hecha'),
                  _ => chore.isDueToday ? '' : tr(' • Hoy no toca'),
                }}'),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (chore.canBeDone)
                      _ActionButton(
                          label: tr('Hecha'),
                          isMain: false,
                          onPressed: () => actions.completeChore(chore)),
                    IconButton(
                      tooltip: tr('Editar {}', [chore.title]),
                      icon: const Icon(Icons.edit_outlined),
                      onPressed: () => showAdaptiveSheetOrDialog(
                          context: context,
                          child: ChoreForm(chore: chore)),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _StatusIcon extends StatelessWidget {
  final ChoreStatus? status;
  const _StatusIcon(this.status);
  @override
  Widget build(BuildContext context) => switch (status) {
        ChoreStatus.approved =>
          Icon(Icons.check_circle, color: context.cashColors.done),
        ChoreStatus.pending =>
          Icon(Icons.hourglass_top, color: context.cashColors.waiting),
        ChoreStatus.rejected => Icon(Icons.replay, color: context.cashColors.waiting),
        null => const Icon(Icons.radio_button_unchecked),
      };
}

Future<void> _showLinkCode(
        BuildContext context, ChildProfile child, String code) =>
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('Vincular el dispositivo de {}', [child.name])),
        scrollable: true,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
                tr('En su dispositivo, abre {} y toca "Es el dispositivo de un hijo o hija". Escribe este código, que vence en 15 minutos y sirve una vez:', [appName])),
            const SizedBox(height: 16),
            Center(
              child: SelectableText(code,
                  style: const TextStyle(
                      fontSize: 26,
                      fontWeight: FontWeight.bold,
                      fontFamily: 'monospace')),
            ),
            const SizedBox(height: 16),
            LockDownload(
                tr('Para bloquear las demás apps en un Android, instala en él la versión de {} con bloqueo:', [appName])),
          ],
        ),
        actions: [
          TextButton(
              onPressed: () => Clipboard.setData(ClipboardData(text: code)),
              child: Text(tr('Copiar código'))),
          FilledButton(
              onPressed: () => Navigator.pop(ctx), child: Text(tr('Listo'))),
        ],
      ),
    );

class ChoreForm extends ConsumerStatefulWidget {
  final Chore? chore;
  const ChoreForm({super.key, this.chore});
  @override
  ConsumerState<ChoreForm> createState() => _ChoreFormState();
}

class _ChoreFormState extends ConsumerState<ChoreForm> {
  late final _titleCtrl = TextEditingController(text: widget.chore?.title);
  late final _minutesCtrl =
      TextEditingController(text: '${widget.chore?.minutes ?? 15}');
  late ChoreRepeat _repeat = widget.chore?.repeat ?? ChoreRepeat.daily;
  late int _days = widget.chore?.days ?? everyDay;
  late final Set<String> _childIds = {
    if (ref.read(childrenProvider) case [final only]) only.id
  };
  String? _error;

  @override
  void dispose() {
    _titleCtrl.dispose();
    _minutesCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final title = _titleCtrl.text.trim();
    final minutes = int.tryParse(_minutesCtrl.text.trim()) ?? 0;
    final chore = widget.chore;
    setState(() => _error = title.isEmpty
        ? tr('Escribe la tarea.')
        : minutes < 1 || minutes > maxChoreMinutes
            ? tr('Los minutos deben estar entre 1 y {}.', [maxChoreMinutes])
            : chore == null && _childIds.isEmpty
                ? tr('Elige quién hará la tarea.')
                : _repeat == ChoreRepeat.daily && _days == 0
                    ? tr('Elige al menos un día.')
                    : null);
    if (_error != null) return;
    final actions = ref.read(choreActionsProvider);
    final days = _repeat == ChoreRepeat.daily ? _days : everyDay;
    final saved = await runAction(
        context,
        () => chore == null
            ? actions.addChore(_childIds.toList(), title, minutes, _repeat,
                days: days)
            : actions.updateChore(chore, title, minutes, _repeat, days: days));
    if (saved && mounted) Navigator.pop(context);
  }

  Future<void> _delete() async {
    if (!await confirmAction(context,
            title: tr('Eliminar tarea'),
            message:
                tr('Si está por aprobar, también se quita. Los minutos ya ganados se quedan.'),
            action: tr('Eliminar')) ||
        !mounted) {
      return;
    }
    final deleted = await runAction(context,
        () => ref.read(choreActionsProvider).deleteChore(widget.chore!));
    if (deleted && mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final children = ref.watch(childrenProvider);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(widget.chore == null ? tr('Nueva tarea') : tr('Editar tarea'),
            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
        const SizedBox(height: 14),
        TextField(
          controller: _titleCtrl,
          textCapitalization: TextCapitalization.sentences,
          decoration: InputDecoration(
              labelText: tr('Tarea'), hintText: tr('Ej. Ordenar el cuarto')),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _minutesCtrl,
          keyboardType: TextInputType.number,
          decoration: InputDecoration(labelText: tr('Minutos que gana')),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          children: [
            for (final repeat in ChoreRepeat.values)
              ChoiceChip(
                label: Text(trFilled(repeat.label)),
                selected: _repeat == repeat,
                onSelected: (_) => setState(() => _repeat = repeat),
              ),
          ],
        ),
        if (_repeat == ChoreRepeat.daily) ...[
          const SizedBox(height: 12),
          Text(tr('¿Qué días?')),
          Wrap(
            spacing: 8,
            children: [
              for (final (i, name) in weekdayNames.indexed)
                FilterChip(
                  label: Text(trFilled(name).substring(0, 3)),
                  tooltip: trFilled(name),
                  selected: _days >> i & 1 == 1,
                  onSelected: (_) => setState(() => _days ^= 1 << i),
                ),
            ],
          ),
        ],
        if (widget.chore == null && children.length > 1) ...[
          const SizedBox(height: 12),
          Text(tr('¿Quién la hace?')),
          Wrap(
            spacing: 8,
            children: [
              for (final child in children)
                FilterChip(
                  label: Text(child.name),
                  selected: _childIds.contains(child.id),
                  onSelected: (on) => setState(() =>
                      on ? _childIds.add(child.id) : _childIds.remove(child.id)),
                ),
            ],
          ),
        ],
        if (_error != null)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Text(_error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error)),
          ),
        const SizedBox(height: 22),
        SaveButton(onPressed: _save, label: tr('Guardar tarea')),
        if (widget.chore != null)
          TextButton(onPressed: _delete, child: Text(tr('Eliminar tarea'))),
      ],
    );
  }
}

/// Agrega varias tareas de una vez, de una lista de ejemplos.
class ChoreIdeasForm extends ConsumerStatefulWidget {
  final ChildProfile? child;
  const ChoreIdeasForm({super.key, this.child});
  @override
  ConsumerState<ChoreIdeasForm> createState() => _ChoreIdeasFormState();
}

class _ChoreIdeasFormState extends ConsumerState<ChoreIdeasForm> {
  final _ideas = choreIdeas();
  final _chosen = <Chore>{};
  late final Set<String> _childIds = {
    if (widget.child case final child?)
      child.id
    else if (ref.read(childrenProvider) case [final only])
      only.id
  };
  String? _error;

  /// A quién le falta esta tarea, entre los hijos o hijas elegidos.
  List<String> _missing(Chore idea) => [
        for (final child in ref.read(childrenProvider))
          if (_childIds.contains(child.id) && !child.hasChore(idea.title))
            child.id
      ];

  /// Las que ya tienen todos no se ofrecen.
  List<Chore> get _offered => [
        for (final idea in _ideas)
          if (_childIds.isEmpty || _missing(idea).isNotEmpty) idea
      ];

  Future<void> _save() async {
    // Se decide antes de guardar, porque la ventana puede cerrarse mientras tanto.
    final chosen = [
      for (final idea in _offered)
        if (_chosen.contains(idea)) (idea, _missing(idea))
    ];
    setState(() => _error = _childIds.isEmpty
        ? tr('Elige quién hará las tareas.')
        : chosen.isEmpty
            ? tr('Elige al menos una tarea.')
            : null);
    if (_error != null) return;
    final actions = ref.read(choreActionsProvider);
    final saved = await runAction(context, () async {
      for (final (idea, childIds) in chosen) {
        await actions.addChore(
            childIds, idea.title, idea.minutes, idea.repeat,
            days: idea.days);
        // Si otra falla, esta no se agrega dos veces.
        _chosen.remove(idea);
      }
    });
    if (!mounted) return;
    if (saved) {
      Navigator.pop(context);
    } else {
      setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final children = ref.watch(childrenProvider);
    final offered = _offered;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(tr('Ideas de tareas'),
            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
        const SizedBox(height: 6),
        Text(offered.isEmpty
            ? tr('Ya están todas en la lista de tareas.')
            : tr('Marca las que quieras. Después puedes cambiar sus minutos y sus días.')),
        if (children.length > 1) ...[
          const SizedBox(height: 12),
          Text(tr('¿Quién las hace?')),
          Wrap(
            spacing: 8,
            children: [
              for (final child in children)
                FilterChip(
                  label: Text(child.name),
                  selected: _childIds.contains(child.id),
                  onSelected: (on) => setState(() =>
                      on ? _childIds.add(child.id) : _childIds.remove(child.id)),
                ),
            ],
          ),
        ],
        const SizedBox(height: 8),
        for (final idea in offered)
          CheckboxListTile(
            key: ValueKey(idea.title),
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            title: Text(idea.title),
            subtitle:
                Text('${minutesLabel(idea.minutes)} • ${idea.repeatLabel}'),
            value: _chosen.contains(idea),
            onChanged: (on) => setState(
                () => on! ? _chosen.add(idea) : _chosen.remove(idea)),
          ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Text(_error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error)),
          ),
        const SizedBox(height: 16),
        if (offered.isNotEmpty)
          SaveButton(onPressed: _save, label: tr('Agregar tareas')),
      ],
    );
  }
}

class _MinutesForm extends ConsumerStatefulWidget {
  final ChildProfile child;
  const _MinutesForm({required this.child});
  @override
  ConsumerState<_MinutesForm> createState() => _MinutesFormState();
}

class _MinutesFormState extends ConsumerState<_MinutesForm> {
  final _minutesCtrl = TextEditingController();
  final _reasonCtrl = TextEditingController();
  bool _give = true;
  String? _error;

  @override
  void dispose() {
    _minutesCtrl.dispose();
    _reasonCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final minutes = int.tryParse(_minutesCtrl.text.trim()) ?? 0;
    if (minutes < 1 || minutes > maxAdjustmentMinutes) {
      setState(() =>
          _error = tr('Escribe un número entre 1 y {}.', [maxAdjustmentMinutes]));
      return;
    }
    final saved = await runAction(
        context,
        () => ref.read(choreActionsProvider).adjustMinutes(widget.child,
            _give ? minutes : -minutes, _reasonCtrl.text.trim()));
    if (saved && mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(tr('Minutos de {}', [widget.child.name]),
              style:
                  const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
          const SizedBox(height: 14),
          SegmentedButton<bool>(
            segments: [
              ButtonSegment(value: true, label: Text(tr('Dar'))),
              ButtonSegment(value: false, label: Text(tr('Quitar'))),
            ],
            selected: {_give},
            onSelectionChanged: (s) => setState(() => _give = s.first),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _minutesCtrl,
            keyboardType: TextInputType.number,
            decoration:
                InputDecoration(labelText: tr('Minutos'), errorText: _error),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _reasonCtrl,
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(labelText: tr('Motivo (opcional)')),
          ),
          const SizedBox(height: 22),
          SaveButton(onPressed: _save, label: tr('Guardar')),
        ],
      );
}

class _LimitsForm extends ConsumerStatefulWidget {
  final ChildProfile child;
  const _LimitsForm({required this.child});
  @override
  ConsumerState<_LimitsForm> createState() => _LimitsFormState();
}

/// Lo que se escribe para unos días, antes de guardarlo.
class _LimitsDraft {
  final TextEditingController minutes;
  bool hasDaily, hasHours;
  int from, to;
  String? minutesError, hoursError;

  _LimitsDraft(UseLimits? limits)
      : minutes = TextEditingController(text: '${limits?.dailyMinutes ?? 60}'),
        hasDaily = limits?.dailyMinutes != null,
        hasHours = limits?.from != null,
        from = limits?.from ?? 15 * 60,
        to = limits?.to ?? 20 * 60;

  int get _minutes => int.tryParse(minutes.text.trim()) ?? 0;

  bool check() {
    minutesError =
        hasDaily && (_minutes < 1 || _minutes > maxAdjustmentMinutes)
            ? tr('Escribe un número entre 1 y {}.', [maxAdjustmentMinutes])
            : null;
    hoursError = hasHours && from >= to
        ? tr('La hora final debe ser después de la inicial, el mismo día.')
        : null;
    return minutesError == null && hoursError == null;
  }

  UseLimits limits({UseLimits? weekend}) => UseLimits(
      dailyMinutes: hasDaily ? _minutes : null,
      from: hasHours ? from : null,
      to: hasHours ? to : null,
      weekend: weekend);
}

class _LimitsFormState extends ConsumerState<_LimitsForm> {
  late final _days = _LimitsDraft(widget.child.limits);
  late final _weekend = _LimitsDraft(widget.child.limits.weekend);
  late bool _hasWeekend = widget.child.limits.weekend != null;

  @override
  void dispose() {
    _days.minutes.dispose();
    _weekend.minutes.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    // Los dos, para mostrar todos los errores a la vez.
    final areValid = [_days.check(), !_hasWeekend || _weekend.check()];
    setState(() {});
    if (areValid.contains(false)) return;
    final saved = await runAction(
        context,
        () => ref.read(choreActionsProvider).setLimits(widget.child,
            _days.limits(weekend: _hasWeekend ? _weekend.limits() : null)));
    if (saved && mounted) Navigator.pop(context);
  }

  List<Widget> _fields(_LimitsDraft draft) => [
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(tr('Máximo por día')),
          value: draft.hasDaily,
          onChanged: (on) => setState(() => draft.hasDaily = on),
        ),
        if (draft.hasDaily)
          TextField(
            controller: draft.minutes,
            keyboardType: TextInputType.number,
            decoration: InputDecoration(
                labelText: tr('Minutos por día'), errorText: draft.minutesError),
          ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(tr('Solo en un horario')),
          value: draft.hasHours,
          onChanged: (on) => setState(() => draft.hasHours = on),
        ),
        if (draft.hasHours)
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton(
                onPressed: () async {
                  final hour = await pickHour(context, draft.from);
                  if (mounted) setState(() => draft.from = hour);
                },
                child: Text(tr('Desde {}', [hourLabel(draft.from)])),
              ),
              OutlinedButton(
                onPressed: () async {
                  final hour = await pickHour(context, draft.to);
                  if (mounted) setState(() => draft.to = hour);
                },
                child: Text(tr('Hasta {}', [hourLabel(draft.to)])),
              ),
            ],
          ),
        if (draft.hoursError != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(draft.hoursError!,
                style: TextStyle(color: context.scheme.error)),
          ),
      ];

  @override
  Widget build(BuildContext context) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(tr('Límites de {}', [widget.child.name]),
              style:
                  const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          Text(
              tr('Los minutos que no alcance a usar se quedan guardados para otro día.')),
          const SizedBox(height: 8),
          if (_hasWeekend) _DaysTitle(tr('Lunes a viernes')),
          ..._fields(_days),
          const Divider(height: 24),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(tr('Otros límites el fin de semana')),
            value: _hasWeekend,
            onChanged: (on) => setState(() => _hasWeekend = on),
          ),
          if (_hasWeekend) ...[
            _DaysTitle(tr('Sábado y domingo')),
            ..._fields(_weekend),
            if (!_weekend.hasDaily && !_weekend.hasHours)
              Text(tr('Sin límites el sábado y el domingo.')),
          ],
          const SizedBox(height: 22),
          SaveButton(onPressed: _save, label: tr('Guardar límites')),
        ],
      );
}

class _DaysTitle extends StatelessWidget {
  final String text;
  const _DaysTitle(this.text);
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Text(text, style: const TextStyle(fontWeight: FontWeight.bold)),
      );
}

class _History extends StatelessWidget {
  final ChildProfile child;
  const _History({required this.child});
  @override
  Widget build(BuildContext context) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(tr('Historial de {}', [child.name]),
              style:
                  const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          if (child.history.isEmpty)
            Text(tr('Todavía no ha ganado ni usado minutos.')),
          for (final entry in child.history)
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: Text(trFilled(entry.description)),
              subtitle: Text(DateFormat('dd/MM, HH:mm').format(entry.date)),
              trailing: Text(
                  '${entry.minutes > 0 ? '+' : '−'}${minutesLabel(entry.minutes)}',
                  style: const TextStyle(fontWeight: FontWeight.bold)),
            ),
        ],
      );
}

// ============================================================================
// PANTALLA DEL HIJO O HIJA
// ============================================================================
/// En la pantalla de entrada: vincula este dispositivo con el código que da una persona adulta.
class LinkChildDeviceButton extends ConsumerWidget {
  const LinkChildDeviceButton({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) => TextButton.icon(
        icon: const Icon(Icons.child_care),
        label: Text(tr('Es el dispositivo de un hijo o hija')),
        onPressed: () => showDialog<void>(
          context: context,
          builder: (_) => _TextDialog(
            title: tr('Vincular este dispositivo'),
            message:
                tr('Tu mamá, papá o quien te cuida ve el código en {}: Tareas, el menú junto a tu nombre, "Vincular su dispositivo".', [appName]),
            label: tr('Código'),
            button: tr('Vincular'),
            capitalization: TextCapitalization.characters,
            onSave: (code) async {
              final device =
                  await ChildDevice.link(ref.read(apiClientProvider), code);
              ref.read(childDeviceProvider.notifier).state = device;
            },
          ),
        ),
      );
}

class ChildHome extends ConsumerStatefulWidget {
  final ChildDevice device;
  const ChildHome({super.key, required this.device});
  @override
  ConsumerState<ChildHome> createState() => _ChildHomeState();
}

class _ChildHomeState extends ConsumerState<ChildHome>
    with WidgetsBindingObserver {
  late final _actions = ref.read(childDeviceActionsProvider(widget.device));
  late ChildProfile? _child = _actions.lastSeen();
  LockStatus? _lock;
  String? _error;
  Timer? _ticker;
  Timer? _refresher;
  int _loadNumber = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _resume();
  }

  void _resume() {
    _pause();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) => _tick());
    _refresher = Timer.periodic(const Duration(seconds: 30), (_) => _load());
    _load();
  }

  void _pause() {
    _ticker?.cancel();
    _refresher?.cancel();
  }

  void _tick() {
    final end = _child?.timerEndsAt;
    if (end == null) return;
    setState(() {});
    // Al acabarse, trae el saldo final.
    if (!end.isAfter(DateTime.now()) && _error == null && !_closing) {
      _closing = true;
      _load().whenComplete(() => _closing = false);
    }
  }

  bool _closing = false;

  Future<void> _load() async {
    final number = ++_loadNumber;
    try {
      final child = await _actions.load();
      if (!mounted || number != _loadNumber) return;
      setState(() {
        _child = child;
        _error = null;
      });
      await _syncLock(child);
    } on CashActionException catch (e) {
      if (!mounted || number != _loadNumber) return;
      if (e.sessionExpired) return _close();
      setState(() => _error = e.message);
    }
  }

  Future<void> _syncLock(ChildProfile child) async {
    if (!DeviceLock.isSupported) return;
    final token = widget.device.token;
    try {
      await DeviceLock.sync(child,
          url: token == null ? null : AppConfig.apiUrl, token: token);
    } on PlatformException catch (e) {
      if (mounted) setState(() => _error = DeviceLock.reason(e));
    }
    final status = await DeviceLock.status();
    if (mounted) setState(() => _lock = status);
  }

  /// Vuelve a la pantalla de entrada, o a la cuenta de la persona adulta.
  Future<void> _close() async {
    if (DeviceLock.isSupported) await DeviceLock.turnOff();
    await ChildDevice.clear();
    ref.read(childDeviceProvider.notifier).state = null;
    if (!AppConfig.isShared) ref.invalidate(childrenProvider);
  }

  Future<void> _change(Future<void> Function() action) async {
    try {
      await action();
    } finally {
      // El aviso diario de este teléfono no debe recordar una tarea que se acaba de hacer.
      if (mounted && widget.device.email != null) {
        ref.invalidate(childrenProvider);
      }
      await _load();
    }
  }

  Future<void> _start() => _change(() async {
        await _actions.startTimer();
        await _show(_child?.started(DateTime.now()));
      });

  Future<void> _stop() => _change(() async {
        await _actions.stopTimer();
        await _show(_child?.stopped(DateTime.now()));
      });

  /// El bloqueo cambia ya, aunque falle la consulta que sigue. Si no, perdería minutos o usaría los que le quedan guardados.
  Future<void> _show(ChildProfile? child) async {
    if (child == null || !mounted) return;
    setState(() => _child = child);
    await _syncLock(child);
  }

  Future<void> _leave() async {
    // Se consulta aquí: sin conexión, _lock puede no saberse todavía.
    if (DeviceLock.isSupported && (await DeviceLock.status()).isConfigured) {
      if (!mounted) return;
      if (!await askPin(context) || !mounted) return;
    }
    final email = widget.device.email;
    if (email == null) {
      if (await confirmAction(context,
          title: tr('Desvincular este dispositivo'),
          message:
              tr('Dejará de mostrar las tareas. Para volver a vincularlo hace falta otro código.'),
          action: tr('Desvincular'))) {
        await _close();
      }
      return;
    }
    final left = await askPassword(
      context,
      title: tr('Volver a la cuenta de la persona adulta'),
      message: tr('Escribe la contraseña de {}.', [email]),
      button: tr('Volver'),
      action: (password) async {
        final user = CashStorageEngine.getRegisteredUsers()
            .where((u) => u.email.toLowerCase() == email.toLowerCase())
            .firstOrNull;
        if (user != null &&
            !await PasswordHasher.verify(password, user.passwordHash)) {
          throw CashActionException(tr('La contraseña no es correcta.'));
        }
      },
    );
    if (left) await _close();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _resume();
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      _pause();
    }
  }

  @override
  void dispose() {
    _pause();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final hasNewVersion = ref.watch(newVersionProvider).valueOrNull != null;
    final child = _child;
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('Hola, {}', [child?.name ?? widget.device.name])),
        actions: [
          IconButton(
              tooltip: tr('Actualizar'),
              icon: const Icon(Icons.refresh),
              onPressed: _load),
          PopupMenuButton<String>(
            tooltip: tr('Para la persona adulta'),
            onSelected: (option) async {
              if (option == 'leave') return _leave();
              // Con el bloqueo puesto, el navegador y el instalador piden el PIN.
              if (option == 'update') return openLink(context, androidDownload);
              if (option == 'language') {
                final language = ref.read(languageProvider.notifier);
                return language.choose(ref.read(languageProvider).other);
              }
              await openLockSettings(context, child?.name ?? widget.device.name);
              if (child != null) await _syncLock(child);
            },
            itemBuilder: (_) => [
              if (DeviceLock.isSupported || DeviceLock.needsOtherVersion)
                PopupMenuItem(
                    value: 'lock', child: Text(tr('Bloqueo del dispositivo'))),
              if (hasNewVersion)
                PopupMenuItem(
                    value: 'update', child: Text(tr('Descargar la versión nueva'))),
              PopupMenuItem(
                  value: 'language',
                  child: Text(ref.read(languageProvider).other.label)),
              PopupMenuItem(
                  value: 'leave',
                  child: Text(widget.device.email == null
                      ? tr('Desvincular este dispositivo')
                      : tr('Volver a la cuenta de la persona adulta'))),
            ],
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: Column(
              children: [
                const SlowServerNote(),
                Expanded(
                  child: child == null
                      ? Center(child: Text(_error ?? tr('Cargando tus tareas...')))
                      : _content(context, child),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _content(BuildContext context, ChildProfile child) {
    final colors = context.scheme;
    final cards = context.cashColors.choreCards;
    final chores = child.chores.where((c) => c.isForToday).toList();
    final now = DateTime.now();
    final using = child.isUsingTime(now);
    final left = child.available(now);
    final over = child.timerEndsAt != null && !using;
    final reason = using || child.balanceMinutes == 0
        ? null
        : child.limits.whyNot(now, child.usedTodayMinutes);
    final today = child.limits
        .endFrom(now, child.balanceMinutes, child.usedTodayMinutes)
        .difference(now);

    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (_error != null)
            Card(
              color: colors.errorContainer,
              child: ListTile(
                  leading: const Icon(Icons.cloud_off), title: Text(_error!)),
            ),
          if (_lock case LockStatus(isConfigured: true, hasPermission: false))
            Card(
              color: colors.errorContainer,
              child: ListTile(
                leading: const Icon(Icons.lock_open),
                title: Text(tr('El bloqueo está apagado')),
                subtitle: Text(
                    tr('Pide a una persona adulta que lo active en el menú de arriba.')),
              ),
            ),
          Card(
            color: colors.primaryContainer,
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                children: [
                  Text(
                      using
                          ? tr('Te quedan')
                          : over
                              ? tr('Se acabó el tiempo')
                              : tr('Tienes'),
                      style: const TextStyle(fontSize: 16)),
                  const SizedBox(height: 4),
                  // Con letra grande no cabe en la línea, y ya es lo más grande de la pantalla.
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                        using
                            ? countdownLabel(left)
                            : minutesLabel(left.inMinutes),
                        style: const TextStyle(
                            fontSize: 48, fontWeight: FontWeight.bold)),
                  ),
                  const SizedBox(height: 16),
                  if (using)
                    _ActionButton(
                        label: tr('Parar y guardar lo que queda'),
                        onPressed: () => _stop())
                  else if (reason != null)
                    Text(tr('{} Tus minutos se quedan guardados.', [reason]),
                        textAlign: TextAlign.center)
                  else if (left > Duration.zero) ...[
                    if (today < left) ...[
                      Text(
                          tr('Ahora puedes usar hasta {}.', [minutesLabel((today.inSeconds / 60).ceil())]),
                          textAlign: TextAlign.center),
                      const SizedBox(height: 12),
                    ],
                    _ActionButton(
                        label: tr('Usar mi tiempo'),
                        onPressed: () => _start()),
                  ] else
                    Text(tr('Haz tus tareas para ganar más minutos.'),
                        textAlign: TextAlign.center),
                ],
              ),
            ),
          ),
          const SizedBox(height: 18),
          Text(tr('Mis tareas'),
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          if (chores.isEmpty)
            Text(child.chores.isEmpty
                ? tr('No tienes tareas por ahora.')
                : tr('Hoy no te toca ninguna tarea.')),
          for (final (i, chore) in chores.indexed)
            Card(
              key: ValueKey(chore.id),
              color: cards[i % cards.length],
              child: ItemTile(
                leading: _StatusIcon(chore.status),
                title: Text(chore.title),
                subtitle: Text(switch (chore.status) {
                  ChoreStatus.pending => tr('Esperando que la aprueben'),
                  ChoreStatus.approved =>
                    tr('Ganaste {}', [minutesLabel(chore.minutes)]),
                  ChoreStatus.rejected =>
                    tr('Falta terminarla • Ganas {}', [minutesLabel(chore.minutes)]),
                  null => tr('Ganas {}', [minutesLabel(chore.minutes)]),
                }),
                trailing: chore.canBeDone
                    ? _ActionButton(
                        label: tr('Ya la hice'),
                        onPressed: () =>
                            _change(() => _actions.markDone(chore)))
                    : null,
              ),
            ),
        ],
      ),
    );
  }
}
