import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import 'api_client.dart';
import 'chores.dart';
import 'theme.dart';

/// Lo que un hijo o hija hizo, ganó y usó cada semana.
class ChildWeeksView extends ConsumerStatefulWidget {
  final ChildProfile child;
  const ChildWeeksView({super.key, required this.child});
  @override
  ConsumerState<ChildWeeksView> createState() => _ChildWeeksViewState();
}

class _ChildWeeksViewState extends ConsumerState<ChildWeeksView> {
  static const _dayNames = [
    'Lunes', 'Martes', 'Miércoles', 'Jueves', 'Viernes', 'Sábado', 'Domingo' //
  ];
  late final _weeks = ref.read(choreActionsProvider).weeks(widget.child);
  int _index = 0;

  static String _dates(DateTime start) {
    final format = DateFormat('dd/MM');
    return '${format.format(start)} al ${format.format(DateTime(start.year, start.month, start.day + 6))}';
  }

  static String _dayText(ChildDay day) => [
        if (day.choresDone > 0)
          day.choresDone == 1 ? '1 tarea' : '${day.choresDone} tareas',
        if (day.earned > 0) 'ganó ${minutesLabel(day.earned)}',
        if (day.used > 0) 'usó ${minutesLabel(day.used)}',
        if (day.removed > 0) 'se le quitaron ${minutesLabel(day.removed)}',
      ].join(' • ');

  @override
  Widget build(BuildContext context) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Semanas de ${widget.child.name}',
              style:
                  const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          FutureBuilder(
            future: _weeks,
            builder: (context, snapshot) => switch (snapshot) {
              AsyncSnapshot(:final data?) => _week(context, data),
              AsyncSnapshot(error: final CashActionException e) =>
                Text(e.message),
              AsyncSnapshot(hasError: true) =>
                const Text('No se pudo cargar el resumen.'),
              _ => const Center(child: CircularProgressIndicator()),
            },
          ),
        ],
      );

  Widget _week(BuildContext context, List<ChildWeek> weeks) {
    final week = weeks[_index];
    final total = week.total;
    Widget row(String label, String value) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(
            children: [
              Expanded(child: Text(label)),
              const SizedBox(width: 12),
              Text(value, style: const TextStyle(fontWeight: FontWeight.bold)),
            ],
          ),
        );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            IconButton(
                tooltip: 'Semana anterior',
                icon: const Icon(Icons.chevron_left),
                onPressed: _index + 1 < weeks.length
                    ? () => setState(() => _index++)
                    : null),
            Expanded(
              child: Text(
                  _index == 0 ? 'Esta semana' : _dates(week.start),
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontWeight: FontWeight.bold)),
            ),
            IconButton(
                tooltip: 'Semana siguiente',
                icon: const Icon(Icons.chevron_right),
                onPressed: _index > 0 ? () => setState(() => _index--) : null),
          ],
        ),
        const SizedBox(height: 8),
        if (total.isEmpty)
          const Text('No hizo tareas ni usó minutos.',
              textAlign: TextAlign.center)
        else ...[
          row('Tareas hechas', '${total.choresDone}'),
          row('Minutos ganados', minutesLabel(total.earned)),
          row('Minutos usados', minutesLabel(total.used)),
          if (total.removed > 0)
            row('Minutos quitados', minutesLabel(total.removed)),
          const Divider(height: 24),
          for (final (i, day) in week.days.indexed)
            if (!day.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(_dayNames[i],
                        style: const TextStyle(fontWeight: FontWeight.bold)),
                    Text(_dayText(day),
                        style:
                            TextStyle(color: context.scheme.onSurfaceVariant)),
                  ],
                ),
              ),
        ],
      ],
    );
  }
}
