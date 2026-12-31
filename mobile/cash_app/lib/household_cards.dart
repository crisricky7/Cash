import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import 'common_widgets.dart';
import 'forecast.dart';
import 'household_actions.dart';
import 'language.dart';
import 'models.dart';
import 'money.dart';
import 'planning.dart';
import 'providers.dart';
import 'theme.dart';


/// Lo que vence pronto y los presupuestos casi usados. No ocupa lugar si no hay nada que avisar.
class AlertsCard extends ConsumerWidget {
  final List<DuePayment> due;
  final void Function(DuePayment payment) onPay;
  const AlertsCard({super.key, required this.due, required this.onPay});

  static String _when(DuePayment p, DateTime now) {
    final days = p.daysFrom(now);
    if (p.isIncome) {
      return switch (days) {
        0 => tr('Llega hoy'),
        1 => tr('Llega mañana'),
        < 0 when p.loan != null =>
          tr('Se esperaba el {}', [DateFormat('dd/MM').format(p.date)]),
        < 0 => tr('Se esperaba el día {}', [p.date.day]),
        _ => tr('Llega en {} días', [days]),
      };
    }
    // Una compra recién diferida puede empezar a pagarse el mes siguiente, así que no se afirma que venció.
    if (days < 0 && p.installment != null) return tr('Se paga el día {}', [p.date.day]);
    return switch (days) {
      0 => tr('Vence hoy'),
      1 => tr('Vence mañana'),
      -1 => tr('Venció ayer'),
      < 0 => tr('Venció hace {} días', [-days]),
      _ => tr('Vence en {} días', [days]),
    };
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = ref.watch(todayProvider);
    final soon = due.where((p) => p.daysFrom(now) <= 7).toList();
    final budgets = budgetAlerts(
        ref.watch(categoriesProvider), ref.watch(monthsProvider).last);
    final coming = comingPayments(ref.watch(recurringBillsProvider), now,
        loans: ref.watch(loansProvider));
    final short = ref.watch(shortPaymentProvider);
    if (soon.isEmpty && budgets.isEmpty && coming.isEmpty && short == null) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    final later =
        due.where((p) => !p.isIncome && p.daysFrom(now) > 7).length;

    bool isLate(DuePayment p) =>
        p.daysFrom(now) < 0 && p.installment == null && !p.isIncome;

    return Card(
      margin: const EdgeInsets.only(top: 16),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(4, 12, 4, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Text(tr('Para atender'),
                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
            ),
            if (short != null)
              ListTile(
                dense: true,
                leading: Icon(Icons.warning_amber, color: scheme.error),
                title: Text(shortText(short)),
                subtitle: Text(tr('Mira tus próximos {} días', [forecastDays])),
                trailing: const Icon(Icons.chevron_right),
                onTap: () {
                  ref.read(copilotSubTabProvider.notifier).state = 2;
                  ref.read(navIndexProvider.notifier).state = 2;
                },
              ),
            for (final p in soon)
              ItemTile(
                dense: true,
                leading: Icon(
                    isLate(p)
                        ? Icons.error_outline
                        : p.isIncome
                            ? Icons.south_west
                            : Icons.schedule,
                    color: isLate(p)
                        ? scheme.error
                        : null),
                title: Text(trFilled(p.title),
                    maxLines: 1, overflow: TextOverflow.ellipsis),
                subtitle: Text('${_when(p, now)} • ${currency.format(p.amount)}'),
                trailing: TextButton(
                    onPressed: () => onPay(p), child: Text(p.isIncome ? tr('Recibir') : tr('Pagar'))),
              ),
            if (later > 0)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 2, 16, 8),
                child: Text(
                    later == 1
                        ? tr('Queda 1 pago más este mes.')
                        : tr('Quedan {} pagos más este mes.', [later]),
                    style: TextStyle(fontSize: 12, color: context.scheme.onSurfaceVariant)),
              ),
            for (final p in coming)
              ListTile(
                dense: true,
                leading: const Icon(Icons.event_outlined),
                title: Text(trFilled(p.title),
                    maxLines: 1, overflow: TextOverflow.ellipsis),
                subtitle: Text('${_when(p, now)} • ${currency.format(p.amount)}'),
              ),
            for (final b in budgets)
              ListTile(
                dense: true,
                leading: Icon(
                    b.isOver ? Icons.trending_up : Icons.speed_outlined,
                    color: b.isOver ? scheme.error : null),
                title: Text(trFilled(b.category.name),
                    maxLines: 1, overflow: TextOverflow.ellipsis),
                subtitle: Text(b.isOver
                    ? tr('Pasaste el presupuesto por {}', [currency.format(b.difference)])
                    : tr('Te quedan {} de {}', [currency.format(b.difference), currency.format(b.category.monthlyBudget)])),
              ),
          ],
        ),
      ),
    );
  }
}

/// Ofrece marcar [bill] como pagado con algo que ya se anotó, para no anotarlo dos veces.
class RecordedPayments extends ConsumerWidget {
  final RecurringBillModel bill;
  const RecordedPayments(this.bill, {super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final options = possiblePayments(bill,
        ref.watch(transactionsListProvider), ref.watch(todayProvider));
    if (options.isEmpty) return const SizedBox.shrink();
    return Card(
      margin: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: Text(tr('¿Ya lo anotaste?'),
                style: const TextStyle(fontWeight: FontWeight.bold)),
          ),
          for (final t in options.take(3))
            ListTile(
              dense: true,
              title: Text(trFilled(t.description),
                  maxLines: 1, overflow: TextOverflow.ellipsis),
              subtitle: Text(
                  '${DateFormat('dd/MM').format(t.date)} • ${currency.format(t.amount)}'),
              trailing: TextButton(
                onPressed: () async {
                  final saved = await runAction(
                      context,
                      () async => ref
                          .read(householdActionsProvider)
                          .linkBill(bill, t));
                  if (saved && context.mounted) Navigator.pop(context);
                },
                child: Text(tr('Es este')),
              ),
            ),
        ],
      ),
    );
  }
}

/// Reparte por igual los gastos del mes y dice quién debe pagar a quién.
class SplitCard extends ConsumerWidget {
  const SplitCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final members = ref.watch(householdMembersProvider);
    final spent = spentByMember(
        members,
        transactionsInMonth(
            ref.watch(transactionsListProvider), ref.watch(todayProvider)));
    String label(String id) {
      final member = members.firstWhere((m) => m.id == id);
      final isRepeated = members.where((m) => m.name == member.name).length > 1;
      return isRepeated ? '${member.name} (${member.email})' : member.name;
    }

    if (spent.length < 2) return const SizedBox.shrink();
    final total = spent.values.fold(0.0, (s, v) => s + v);
    final payments = settleUp(spent);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.balance, color: context.scheme.primary),
                SizedBox(width: 10),
                Expanded(
                  child: Text(tr('Para quedar a mano este mes'),
                      style:
                          TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                ),
              ],
            ),
            const SizedBox(height: 10),
            if (payments.isEmpty)
              Text(total == 0
                  ? tr('Todavía no hay gastos este mes.')
                  : tr('Todas las personas han puesto lo mismo.')),
            for (final p in payments)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Text(
                    tr('{} paga {} a {}', [label(p.from), currency.format(p.amount), label(p.to)]),
                    style: const TextStyle(fontWeight: FontWeight.w600)),
              ),
            const SizedBox(height: 6),
            Text(
              tr('Gastos del mes: {}. A cada persona le tocan {}, si cada una pagó con su propio dinero.', [currency.format(total), currency.format(total / spent.length)]),
              style: TextStyle(fontSize: 12, color: context.scheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }
}
