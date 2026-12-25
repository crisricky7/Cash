import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import 'common_widgets.dart';
import 'household_actions.dart';
import 'models.dart';
import 'money.dart';
import 'month_report.dart';
import 'payments.dart';
import 'providers.dart';
import 'theme.dart';

// ============================================================================
// PESTAÑA 3: DIFERIDOS DE TARJETAS, METAS DE AHORRO Y COPILOTO 50/30/20
// ============================================================================
class CopilotCardsAndGoalsView extends ConsumerWidget {
  const CopilotCardsAndGoalsView({super.key});

  void _openAddInstallmentModal(BuildContext context) {
    showAdaptiveSheetOrDialog(
      context: context,
      child: const _AddInstallmentForm(),
    );
  }

  void _openAddGoalModal(BuildContext context) {
    showAdaptiveSheetOrDialog(
      context: context,
      child: const _AddGoalForm(),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final subTab = ref.watch(copilotSubTabProvider);
    final installments = ref.watch(installmentsProvider);
    final goals = ref.watch(savingsGoalsProvider);
    final currency = NumberFormat.currency(symbol: '\$', decimalDigits: 2);

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 104),
      children: [
        SegmentedButton<int>(
          segments: const [
            ButtonSegment(
              value: 0,
              icon: Icon(Icons.credit_score, size: 18),
              label: Text('Tarjetas y Diferidos'),
            ),
            ButtonSegment(
              value: 1,
              icon: Icon(Icons.savings_outlined, size: 18),
              label: Text('Metas de Ahorro'),
            ),
            ButtonSegment(
              value: 2,
              icon: Icon(Icons.auto_graph, size: 18),
              label: Text('Meses'),
            ),
          ],
          selected: {subTab},
          onSelectionChanged: (s) =>
              ref.read(copilotSubTabProvider.notifier).state = s.first,
        ),
        const SizedBox(height: 18),

        // SUB-VISTA 0: TARJETAS DE CRÉDITO Y DIFERIDOS
        if (subTab == 0) ...[
          Wrap(
            spacing: 10,
            runSpacing: 8,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              const Text('Mis Compras Diferidas y Tarjetas',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
              FilledButton.icon(
                onPressed: () => _openAddInstallmentModal(context),
                icon: const Icon(Icons.add_card, size: 18),
                label: const Text('+ Nuevo Diferido'),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (installments.isEmpty)
            Card(
              child: Padding(
                padding: EdgeInsets.all(20),
                child: Text(
                  'Aún no has registrado compras diferidas. Usa el botón "+ Nuevo Diferido" para llevar el control de tus cuotas y fechas de corte.',
                  style: TextStyle(fontSize: 12, color: context.scheme.onSurfaceVariant),
                ),
              ),
            ),
          ...installments.map((inst) {
            final progress =
                (inst.paidMonths / inst.totalMonths).clamp(0.0, 1.0);
            return Card(
              margin: const EdgeInsets.only(bottom: 12),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Text(
                              '${inst.cardName} • ${inst.description}',
                              style: const TextStyle(
                                  fontWeight: FontWeight.bold, fontSize: 15)),
                        ),
                        IconButton(
                          icon: Icon(Icons.delete_outline,
                              size: 18, color: context.scheme.error),
                          onPressed: () => runAction(context, () => ref.read(householdActionsProvider).deleteInstallment(inst)),
                        ),
                      ],
                    ),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        Chip(
                          visualDensity: VisualDensity.compact,
                          label: Text(
                              'Corte: Día ${inst.cutOffDay} | Pago: Día ${inst.paymentDueDay}',
                              style: const TextStyle(fontSize: 11)),
                        ),
                        Chip(
                          visualDensity: VisualDensity.compact,
                          label: Text(
                              'Cuota: ${currency.format(inst.nextQuota > 0 ? inst.nextQuota : inst.monthlyQuota)}/mes',
                              style: const TextStyle(fontSize: 11)),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    LinearProgressIndicator(value: progress, minHeight: 8),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 12,
                      runSpacing: 8,
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          'Pagadas: ${inst.paidMonths}/${inst.totalMonths} cuotas • Saldo restante: ${currency.format(inst.remainingBalance)}',
                          style: const TextStyle(fontSize: 13),
                        ),
                        if (inst.paidMonths < inst.totalMonths)
                          FilledButton.tonal(
                            onPressed: () =>
                                openInstallmentPayment(context, ref, inst),
                            child: const Text('Registrar Cuota Pagada'),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            );
          }),
        ],

        // SUB-VISTA 1: METAS DE AHORRO
        if (subTab == 1) ...[
          Wrap(
            spacing: 10,
            runSpacing: 8,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              const Text('Mis Metas de Ahorro',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
              FilledButton.icon(
                onPressed: () => _openAddGoalModal(context),
                icon: const Icon(Icons.add, size: 18),
                label: const Text('+ Nueva Meta'),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (goals.isEmpty)
            Card(
              child: Padding(
                padding: EdgeInsets.all(20),
                child: Text(
                  'Crea tu primera meta de ahorro (ej. Fondo de Emergencia, Vacaciones, Vehículo) pulsando "+ Nueva Meta".',
                  style: TextStyle(fontSize: 12, color: context.scheme.onSurfaceVariant),
                ),
              ),
            ),
          ...goals.map((g) {
            final pct =
                g.targetAmount > 0 ? (g.currentAmount / g.targetAmount).clamp(0.0, 1.0) : 0.0;
            return Card(
              margin: const EdgeInsets.only(bottom: 12),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Text(g.title,
                              style: const TextStyle(
                                  fontSize: 16, fontWeight: FontWeight.bold)),
                        ),
                        Chip(
                          visualDensity: VisualDensity.compact,
                          label: Text(g.deadline,
                              style: const TextStyle(fontSize: 11)),
                        ),
                        EditMenu(
                          onEdit: () => showAdaptiveSheetOrDialog(
                              context: context,
                              child: _AddGoalForm(existing: g)),
                          onDelete: () => runAction(context, () => ref.read(householdActionsProvider).deleteGoal(g)),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    LinearProgressIndicator(value: pct, minHeight: 9),
                    if (g.monthlyNeeded(DateTime.now()) case final needed?) ...[
                      const SizedBox(height: 8),
                      Text(
                          'Para llegar a tiempo, ahorra ${currency.format(needed)} al mes.',
                          style: const TextStyle(fontSize: 12)),
                    ],
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 12,
                      runSpacing: 8,
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                            'Ahorrado: ${currency.format(g.currentAmount)} de ${currency.format(g.targetAmount)} (${(pct * 100).toInt()}%)'),
                        FilledButton.tonalIcon(
                          onPressed: () => showAdaptiveSheetOrDialog(
                            context: context,
                            child: _GoalContributionForm(goal: g),
                          ),
                          icon: const Icon(Icons.add, size: 16),
                          label: const Text('Abonar'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            );
          }),
        ],

        // SUB-VISTA 2: MESES, COMPARACIÓN Y 50/30/20
        if (subTab == 2) const MonthReportView(),
      ],
    );
  }
}

class _AddInstallmentForm extends ConsumerStatefulWidget {
  const _AddInstallmentForm();
  @override
  ConsumerState<_AddInstallmentForm> createState() =>
      _AddInstallmentFormState();
}

class _AddInstallmentFormState extends ConsumerState<_AddInstallmentForm> {
  final _cardCtrl = TextEditingController();
  final _descCtrl = TextEditingController();
  final _totalCtrl = TextEditingController();
  final _monthsCtrl = TextEditingController(text: '12');
  final _cutOffCtrl = TextEditingController(text: '15');
  final _dueDayCtrl = TextEditingController(text: '2');

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(authSessionProvider);

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text('Registrar Nueva Compra Diferida',
            style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
        const SizedBox(height: 14),
        TextField(
          controller: _cardCtrl,
          decoration: const InputDecoration(
            labelText: 'Tarjeta de Crédito (Ej. Visa Pichincha, Diners)',
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _descCtrl,
          decoration: const InputDecoration(
            labelText: 'Descripción de la Compra',
          ),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _totalCtrl,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(
                  labelText: 'Monto Total (USD)',
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: TextField(
                controller: _monthsCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Plazo (Meses)',
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _cutOffCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Día de Corte (1-31)',
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: TextField(
                controller: _dueDayCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Día Máx. Pago (1-31)',
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 20),
        Row(
          children: [
            Expanded(
              child: OutlinedButton(
                style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 14)),
                onPressed: () => Navigator.pop(context),
                child: const Text('Cancelar'),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              flex: 2,
              child: SaveButton(
                label: 'Guardar Diferido',
                onPressed: () async {
                  final total = parseAmount(_totalCtrl.text) ?? 0.0;
                  final months = int.tryParse(_monthsCtrl.text) ?? 12;
                  if (_cardCtrl.text.trim().isEmpty ||
                      _descCtrl.text.trim().isEmpty ||
                      total <= 0 ||
                      months < 1 ||
                      user == null) return;
                  final saved = await runAction(
                    context,
                    () => ref.read(householdActionsProvider).addInstallment(CreditInstallmentModel(
                          id: newLocalId(),
                          cardName: _cardCtrl.text.trim(),
                          description: _descCtrl.text.trim(),
                          totalAmount: total,
                          totalMonths: months,
                          paidMonths: 0,
                          cutOffDay: (int.tryParse(_cutOffCtrl.text) ?? 15).clamp(1, 31),
                          paymentDueDay: (int.tryParse(_dueDayCtrl.text) ?? 2).clamp(1, 31),
                        )),
                  );
                  if (saved && context.mounted) Navigator.pop(context);
                },
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _AddGoalForm extends ConsumerStatefulWidget {
  final SavingsGoalModel? existing;
  const _AddGoalForm({this.existing});
  @override
  ConsumerState<_AddGoalForm> createState() => _AddGoalFormState();
}

class _AddGoalFormState extends ConsumerState<_AddGoalForm> {
  late final _existing = widget.existing;
  late final _titleCtrl = TextEditingController(text: _existing?.title);
  late final _targetCtrl =
      TextEditingController(text: _existing?.targetAmount.toStringAsFixed(2));
  late final _savedBefore = _existing?.currentAmount.toStringAsFixed(2) ?? '0';
  late final _initialCtrl = TextEditingController(text: _savedBefore);
  late DateTime _deadline =
      DateFormat('dd/MM/yyyy').tryParse(_existing?.deadline ?? '') ??
          DateTime.now().add(const Duration(days: 180));

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(authSessionProvider);

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(_existing == null ? 'Nueva Meta de Ahorro' : 'Editar meta',
            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
        const SizedBox(height: 14),
        TextField(
          controller: _titleCtrl,
          decoration: const InputDecoration(
            labelText: 'Nombre de la Meta (Ej. Fondo de Emergencia, Viaje)',
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _targetCtrl,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: const InputDecoration(
            labelText: 'Monto Objetivo (USD)',
            prefixIcon: Icon(Icons.attach_money),
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _initialCtrl,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: const InputDecoration(
            labelText: 'Ahorrado hasta hoy (USD)',
            prefixIcon: Icon(Icons.savings_outlined),
          ),
        ),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          onPressed: () async {
            final picked = await showDatePicker(
              context: context,
              initialDate: _deadline,
              firstDate: _deadline.isBefore(DateTime.now())
                  ? _deadline
                  : DateTime.now(),
              lastDate: DateTime.now().add(const Duration(days: 365 * 40)),
            );
            if (picked != null) setState(() => _deadline = picked);
          },
          icon: const Icon(Icons.event),
          label: Text('Fecha meta: ${DateFormat('dd/MM/yyyy').format(_deadline)}'),
        ),
        const SizedBox(height: 20),
        Row(
          children: [
            Expanded(
              child: OutlinedButton(
                style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 14)),
                onPressed: () => Navigator.pop(context),
                child: const Text('Cancelar'),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              flex: 2,
              child: SaveButton(
                label: 'Guardar Meta',
                onPressed: () async {
                  final target = parseAmount(_targetCtrl.text) ?? 0.0;
                  final title = _titleCtrl.text.trim();
                  final current = parseAmount(_initialCtrl.text) ?? 0.0;
                  if (title.isEmpty ||
                      target <= 0 ||
                      current < 0 ||
                      user == null) return;
                  final deadline = DateFormat('dd/MM/yyyy').format(_deadline);
                  final actions = ref.read(householdActionsProvider);
                  final saved = await runAction(
                    context,
                    () => _existing != null
                        ? actions.updateGoal(
                            _existing,
                            title,
                            target,
                            deadline,
                            _initialCtrl.text == _savedBefore ? null : current)
                        : actions.addGoal(SavingsGoalModel(
                            id: newLocalId(),
                            title: title,
                            targetAmount: target,
                            currentAmount: current,
                            deadline: deadline,
                          )),
                  );
                  if (saved && context.mounted) Navigator.pop(context);
                },
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _GoalContributionForm extends ConsumerStatefulWidget {
  final SavingsGoalModel goal;
  const _GoalContributionForm({required this.goal});
  @override
  ConsumerState<_GoalContributionForm> createState() =>
      _GoalContributionFormState();
}

class _GoalContributionFormState extends ConsumerState<_GoalContributionForm> {
  final _amountCtrl = TextEditingController();

  @override
  void dispose() {
    _amountCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final user = ref.read(authSessionProvider);
    final amount = parseAmount(_amountCtrl.text) ?? 0.0;
    if (user == null || amount <= 0) return;
    final saved = await runAction(
        context,
        () => ref.read(householdActionsProvider)
            .contributeToGoal(widget.goal, amount));
    if (saved && mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Abonar a ${widget.goal.title}',
              style:
                  const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
          const SizedBox(height: 14),
          TextField(
            controller: _amountCtrl,
            autofocus: true,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(
              labelText: 'Monto (USD)',
              helperText: 'Marca el avance de la meta. No cambia tus saldos.',
              prefixIcon: Icon(Icons.attach_money),
            ),
          ),
          const SizedBox(height: 22),
          SaveButton(onPressed: _save, label: 'Guardar abono'),
        ],
      );
}
