import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import 'money.dart';
import 'planning.dart';
import 'providers.dart';
import 'theme.dart';

final _currency = NumberFormat.currency(symbol: '\$', decimalDigits: 2);

const monthNames = [
  'enero', 'febrero', 'marzo', 'abril', 'mayo', 'junio', //
  'julio', 'agosto', 'septiembre', 'octubre', 'noviembre', 'diciembre'
];

String monthName(DateTime month) => monthNames[month.month - 1];
String _capital(String text) => '${text[0].toUpperCase()}${text.substring(1)}';
String _title(DateTime month) => '${_capital(monthName(month))} ${month.year}';

// ============================================================================
// MESES: RESUMEN, COMPARACIÓN Y REGLA 50/30/20
// ============================================================================
class MonthReportView extends ConsumerStatefulWidget {
  const MonthReportView({super.key});
  @override
  ConsumerState<MonthReportView> createState() => _MonthReportViewState();
}

class _MonthReportViewState extends ConsumerState<MonthReportView> {
  DateTime? _selected; // Null es el mes actual

  void _copyCsv() {
    Clipboard.setData(ClipboardData(
        text: generateTransactionsCsv(ref.read(transactionsListProvider))));
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('Movimientos copiados. Pégalos en Excel o Google Sheets.')));
  }

  @override
  Widget build(BuildContext context) {
    final months = ref.watch(monthsProvider);
    final categories = ref.watch(categoriesProvider);
    var index = months.indexWhere((m) => m.month == _selected);
    if (index < 0) index = months.length - 1;
    final month = months[index];
    final previous = index > 0 ? months[index - 1] : null;
    void show(int i) => setState(() =>
        _selected = i == months.length - 1 ? null : months[i].month);

    final buckets = {for (final c in categories) c.name: c.bucket503020};
    var needs = 0.0, wants = 0.0;
    month.expenseByCategory.forEach((name, total) {
      if (buckets[name]?.contains('30%') ?? false) {
        wants += total;
      } else {
        needs += total;
      }
    });
    double ratio(double amount, double share) => month.income > 0
        ? (amount / (month.income * share)).clamp(0.0, 1.0)
        : 0.0;
    final saved = max(0.0, month.balance);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            IconButton(
              tooltip: 'Mes anterior',
              onPressed: index > 0 ? () => show(index - 1) : null,
              icon: const Icon(Icons.chevron_left),
            ),
            Expanded(
              child: Text(_title(month.month),
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                      fontSize: 20, fontWeight: FontWeight.bold)),
            ),
            IconButton(
              tooltip: 'Mes siguiente',
              onPressed:
                  index < months.length - 1 ? () => show(index + 1) : null,
              icon: const Icon(Icons.chevron_right),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 28,
                  runSpacing: 12,
                  children: [
                    _Figure('Ingresos', month.income, previous?.income,
                        previous?.month),
                    _Figure('Gastos', month.expense, previous?.expense,
                        previous?.month),
                    _Figure('Te quedó', month.balance, previous?.balance,
                        previous?.month),
                  ],
                ),
                if (months.length > 1) ...[
                  const SizedBox(height: 20),
                  MonthsChart(months: months, selected: index, onSelect: show),
                ] else
                  Padding(
                    padding: EdgeInsets.only(top: 14),
                    child: Text(
                        'Desde el segundo mes con movimientos verás aquí la comparación.',
                        style: TextStyle(fontSize: 12, color: context.scheme.onSurfaceVariant)),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),
        if (month.expenseByCategory.isNotEmpty)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text('En qué se fue el dinero',
                      style:
                          TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                  for (final e in month.expenseByCategory.entries.toList()
                    ..sort((a, b) => b.value.compareTo(a.value)))
                    _CategoryRow(e.key, e.value,
                        share: e.value / month.expense,
                        before: previous?.expenseByCategory[e.key] ?? 0,
                        beforeMonth: previous?.month),
                ],
              ),
            ),
          ),
        const SizedBox(height: 14),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Regla 50% Necesidades / 30% Deseos / 20% Ahorro',
                    style:
                        TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                const SizedBox(height: 14),
                _RuleBar(
                  title: 'Necesidades Básicas (Meta <= 50%)',
                  amount: needs,
                  target: month.income * 0.50,
                  ratio: ratio(needs, 0.50),
                  color: context.scheme.primary,
                ),
                const SizedBox(height: 12),
                _RuleBar(
                  title: 'Estilo de Vida y Ocio (Meta <= 30%)',
                  amount: wants,
                  target: month.income * 0.30,
                  ratio: ratio(wants, 0.30),
                  color: context.cashColors.waiting,
                ),
                const SizedBox(height: 12),
                _RuleBar(
                  title: 'Ahorro Neto Disponible (Meta >= 20%)',
                  amount: saved,
                  target: month.income * 0.20,
                  ratio: ratio(saved, 0.20),
                  color: context.cashColors.done,
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),
        Card(
          child: ListTile(
            leading: CircleAvatar(
              backgroundColor: context.cashColors.waitingContainer,
              child: Icon(Icons.bug_report, color: context.cashColors.waiting),
            ),
            title: const Text('Gastos hormiga (hasta \$15)',
                style: TextStyle(fontWeight: FontWeight.bold)),
            subtitle: Text(
                '${month.smallCount} en ${monthName(month.month)}, ${_currency.format(month.smallTotal)} en total. A ese ritmo serían ${_currency.format(month.smallTotal * 12)} al año.'),
          ),
        ),
        const SizedBox(height: 14),
        OutlinedButton.icon(
          onPressed: _copyCsv,
          icon: const Icon(Icons.copy, size: 18),
          label: const Text('Copiar movimientos para Excel (CSV)'),
        ),
      ],
    );
  }
}

class _Figure extends StatelessWidget {
  final String label;
  final double value;
  final double? before;
  final DateTime? beforeMonth;
  const _Figure(this.label, this.value, this.before, this.beforeMonth);

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: const TextStyle(fontSize: 12)),
          Text(_currency.format(value),
              style:
                  const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
          if (before != null)
            Text('${_capital(monthName(beforeMonth!))}: ${_currency.format(before)}',
                style: TextStyle(fontSize: 11, color: context.scheme.onSurfaceVariant)),
        ],
      );
}

class _CategoryRow extends StatelessWidget {
  final String name;
  final double total;
  final double share;
  final double before;
  final DateTime? beforeMonth;
  const _CategoryRow(this.name, this.total,
      {required this.share, required this.before, required this.beforeMonth});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: double.infinity,
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                spacing: 8,
                children: [
                  Text(name,
                      style: const TextStyle(fontWeight: FontWeight.w600)),
                  Text(_currency.format(total),
                      style: const TextStyle(fontWeight: FontWeight.bold)),
                ],
              ),
            ),
            const SizedBox(height: 5),
            LinearProgressIndicator(
                value: share,
                minHeight: 6,
                borderRadius: BorderRadius.circular(3)),
            const SizedBox(height: 4),
            Text(
              '${(share * 100).round()}% de los gastos'
              '${beforeMonth == null ? '' : ' • En ${monthName(beforeMonth!)}: ${_currency.format(before)}'}',
              style: TextStyle(fontSize: 11, color: context.scheme.onSurfaceVariant),
            ),
          ],
        ),
      );
}

/// Ingresos y gastos de cada mes. Tocar un mes lo muestra.
class MonthsChart extends StatelessWidget {
  final List<MonthSummary> months;
  final int selected;
  final ValueChanged<int> onSelect;
  const MonthsChart(
      {super.key,
      required this.months,
      required this.selected,
      required this.onSelect});

  static const _height = 130.0;

  @override
  Widget build(BuildContext context) {
    final incomeColor = context.cashColors.incomeBar;
    final expenseColor = context.cashColors.expenseBar;
    final top = months.fold(1.0, (m, s) => max(m, max(s.income, s.expense)));
    final scheme = Theme.of(context).colorScheme;

    Widget bar(double value, Color color) => Container(
          width: 9,
          height: value <= 0 ? 0 : max(2, _height * value / top),
          decoration: BoxDecoration(
              color: color,
              borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(4))),
        );
    Widget legend(String text, Color color) => Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
                width: 10,
                height: 10,
                decoration: BoxDecoration(
                    color: color, borderRadius: BorderRadius.circular(2))),
            const SizedBox(width: 6),
            Text(text, style: const TextStyle(fontSize: 12)),
          ],
        );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            legend('Ingresos', incomeColor),
            const SizedBox(width: 16),
            legend('Gastos', expenseColor),
            const Spacer(),
            Text('Máximo ${_currency.format(top)}',
                style: TextStyle(fontSize: 11, color: context.scheme.onSurfaceVariant)),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            for (final (i, m) in months.indexed)
              Expanded(
                child: Tooltip(
                  message:
                      '${_title(m.month)}\nIngresos ${_currency.format(m.income)}\nGastos ${_currency.format(m.expense)}',
                  child: Semantics(
                    button: true,
                    selected: i == selected,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(8),
                      onTap: () => onSelect(i),
                      child: Container(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(8),
                          color: i == selected
                              ? scheme.onSurface.withOpacity(0.07)
                              : null,
                        ),
                        padding: const EdgeInsets.only(top: 6),
                        child: Column(
                          children: [
                            Container(
                              height: _height,
                              decoration: BoxDecoration(
                                  border: Border(
                                      bottom: BorderSide(
                                          color: scheme.outlineVariant))),
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  bar(m.income, incomeColor),
                                  const SizedBox(width: 2),
                                  bar(m.expense, expenseColor),
                                ],
                              ),
                            ),
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 5),
                              child: Text(monthName(m.month).substring(0, 3),
                                  maxLines: 1,
                                  style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: i == selected
                                          ? FontWeight.bold
                                          : FontWeight.normal)),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }
}

class _RuleBar extends StatelessWidget {
  final String title;
  final double amount;
  final double target;
  final double ratio;
  final Color color;

  const _RuleBar({
    required this.title,
    required this.amount,
    required this.target,
    required this.ratio,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          spacing: 8,
          children: [
            Text(title,
                style:
                    const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
            Text('${_currency.format(amount)} / ${_currency.format(target)}',
                style: const TextStyle(fontSize: 12)),
          ],
        ),
        const SizedBox(height: 6),
        LinearProgressIndicator(
          value: ratio,
          minHeight: 8,
          color: color,
          borderRadius: BorderRadius.circular(5),
        ),
      ],
    );
  }
}
