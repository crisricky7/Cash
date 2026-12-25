import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import 'account_dialogs.dart';
import 'api_client.dart';
import 'common_widgets.dart';
import 'household_actions.dart';
import 'household_cards.dart';
import 'invoice_view.dart';
import 'loans.dart';
import 'models.dart';
import 'money.dart';
import 'movement_form.dart';
import 'payments.dart';
import 'planning.dart';
import 'providers.dart';
import 'shopping_view.dart';
import 'theme.dart';

// ============================================================================
// PESTAÑA 1: "HOY" (RESUMEN Y MOVIMIENTOS)
// ============================================================================
class TodayDashboardView extends ConsumerStatefulWidget {
  const TodayDashboardView({super.key});
  @override
  ConsumerState<TodayDashboardView> createState() => _TodayDashboardViewState();
}

class _TodayDashboardViewState extends ConsumerState<TodayDashboardView> {
  final _magicInputCtrl = TextEditingController();
  String? _selectedAuthor;
  bool _savingQuick = false;

  Future<void> _executeMagicInput(String rawInput) async {
    final user = ref.read(authSessionProvider);
    if (user == null) return;
    final accounts = ref.read(moneyAccountsProvider);
    final categories = ref.read(categoriesProvider);
    final parsed = SmartInputParser.parse(rawInput, accounts, categories);

    if (parsed == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
              'Escribe concepto y monto. Ejemplo: "Almuerzo 8.50 deuna" o "Sueldo 1200"'),
        ),
      );
      return;
    }

    if (_savingQuick) return;
    setState(() => _savingQuick = true);
    final saved = await runAction(
      context,
      () => ref.read(householdActionsProvider).addMovement(TxItem(
            id: newLocalId(),
            description: parsed.description,
            amount: parsed.amount,
            type: parsed.type,
            categoryName: parsed.category,
            accountName: parsed.accountName,
            memberName: _selectedAuthor ?? user.fullName,
          )),
    );
    if (!mounted) return;
    setState(() => _savingQuick = false);
    if (saved) _magicInputCtrl.clear();
  }

  Future<void> _deleteTransactionAndRevertBalance(TxItem tx) async {
    final deleted = await runAction(
        context, () => ref.read(householdActionsProvider).deleteMovement(tx));
    if (deleted && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
            content: Text('Movimiento eliminado y saldo actualizado.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final accounts = ref.watch(moneyAccountsProvider);
    final allTx = ref.watch(transactionsListProvider);
    final bills = ref.watch(recurringBillsProvider);
    final installments = ref.watch(installmentsProvider);
    final members = ref.watch(householdMembersProvider);
    final isFamily = ref.watch(isFamilyModeProvider);
    final selectedMember = ref.watch(selectedMemberFilterProvider);
    final searchQuery = ref.watch(searchQueryProvider);
    final currency = NumberFormat.currency(symbol: '\$', decimalDigits: 2);

    if (members.isNotEmpty &&
        (_selectedAuthor == null ||
            !members.any((m) => m.name == _selectedAuthor))) {
      _selectedAuthor = members.first.name;
    }

    final totalBalance = accounts.fold(0.0, (s, a) => s + a.balance);
    final loans = ref.watch(loansProvider);
    final netWorth = totalBalance + loans.fold(0.0, (s, a) => s + a.balance);
    final bankBalance = accounts
        .where((a) =>
            a.type == 'Banco' || a.type == 'Ahorro' || a.type == 'Cooperativa')
        .fold(0.0, (s, a) => s + a.balance);
    final digitalWalletBalance = accounts
        .where((a) => a.type == 'Billetera Digital')
        .fold(0.0, (s, a) => s + a.balance);
    final cashBalance =
        accounts.where((a) => a.type == 'Efectivo').fold(0.0, (s, a) => s + a.balance);

    final now = ref.watch(todayProvider);
    final monthTx = transactionsInMonth(allTx, now);
    final income =
        monthTx.where((t) => t.type == 1).fold(0.0, (s, t) => s + t.amount);
    final expense =
        monthTx.where((t) => t.type == 2).fold(0.0, (s, t) => s + t.amount);
    final savingsRate =
        income > 0 ? ((income - expense) / income * 100).clamp(0.0, 100.0) : 0.0;

    final due = duePayments(bills, installments, allTx, now, loans: loans);
    final pendingPayments = due
        .where((p) => !p.isIncome)
        .fold(0.0, (s, p) => s + p.amount);
    final freeMonthMoney =
        (totalBalance - pendingPayments).clamp(0.0, double.infinity);

    final daysInMonth = DateUtils.getDaysInMonth(now.year, now.month);
    final remainingDays = (daysInMonth - now.day + 1).clamp(1, 31);
    final safeToSpendToday = freeMonthMoney / remainingDays;

    final txAuthors =
        monthTx.where((t) => t.type == 2).map((t) => t.memberName).toSet().toList();
    final filteredTx = allTx.where((t) {
      final matchesMember =
          selectedMember == null || t.memberName == selectedMember;
      final matchesSearch = searchQuery.isEmpty ||
          t.description.toLowerCase().contains(searchQuery.toLowerCase()) ||
          t.categoryName.toLowerCase().contains(searchQuery.toLowerCase()) ||
          t.accountName.toLowerCase().contains(searchQuery.toLowerCase());
      return matchesMember && matchesSearch;
    }).toList();

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 104),
      children: [
        const DeviceDataCard(),
        // 1. TARJETA PRINCIPAL DE DISPONIBLE DIARIO Y SALDOS
        Card(
          elevation: 0,
          color: Theme.of(context).colorScheme.primaryContainer,
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 16,
                  runSpacing: 12,
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          isFamily
                              ? 'Disponible para gastar hoy en familia ($remainingDays días restantes):'
                              : 'Disponible para gastar hoy ($remainingDays días restantes):',
                          style: const TextStyle(
                              fontSize: 13, fontWeight: FontWeight.w600),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          currency.format(safeToSpendToday),
                          style: const TextStyle(
                              fontSize: 36, fontWeight: FontWeight.bold),
                        ),
                        if (pendingPayments > 0)
                          Text(
                              'Ya descuenta ${currency.format(pendingPayments)} de pagos de este mes',
                              style: const TextStyle(fontSize: 12)),
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 12,
                          children: [
                            Text('▲ Ingresos del mes: ${currency.format(income)}',
                                style: TextStyle(
                                    color: context.cashColors.income,
                                    fontWeight: FontWeight.bold,
                                    fontSize: 12)),
                            Text('▼ Gastos del mes: ${currency.format(expense)}',
                                style: TextStyle(
                                    color: context.cashColors.expense,
                                    fontWeight: FontWeight.bold,
                                    fontSize: 12)),
                          ],
                        ),
                      ],
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 10),
                      decoration: BoxDecoration(
                        color: Theme.of(context)
                            .colorScheme
                            .surface
                            .withOpacity(0.9),
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Column(
                        children: [
                          const Text('Patrimonio Total',
                              style: TextStyle(
                                  fontSize: 11, fontWeight: FontWeight.bold)),
                          Text(currency.format(netWorth),
                              style: TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.bold,
                                  color: context.scheme.primary)),
                          Text('Tasa Ahorro: ${savingsRate.toStringAsFixed(0)}%',
                              style: const TextStyle(fontSize: 11)),
                          if (loans.any((l) => l.balance != 0))
                            Text(loanSummary(loans),
                                style: const TextStyle(fontSize: 11)),
                        ],
                      ),
                    ),
                  ],
                ),
                const Divider(height: 22),
                Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  children: [
                    _BalancePill(
                      icon: Icons.account_balance,
                      label: 'Bancos y Ahorros',
                      amount: currency.format(bankBalance),
                    ),
                    _BalancePill(
                      icon: Icons.qr_code_2,
                      label: 'Saldo Billetera Digital',
                      amount: currency.format(digitalWalletBalance),
                      highlight: true,
                    ),
                    _BalancePill(
                      icon: Icons.payments_outlined,
                      label: 'Efectivo Disponible',
                      amount: currency.format(cashBalance),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),

        // 2. BARRA DE REGISTRO RÁPIDO EN 3 SEGUNDOS
        Card(
          elevation: 1,
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.bolt, color: context.scheme.primary, size: 18),
                        SizedBox(width: 6),
                        Text(
                          'Registro Rápido en 1 Línea',
                          style: TextStyle(
                              fontWeight: FontWeight.bold, fontSize: 14),
                        ),
                      ],
                    ),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (!AppConfig.isShared && isFamily && members.isNotEmpty)
                          DropdownButton<String>(
                            value: _selectedAuthor,
                            underline: const SizedBox.shrink(),
                            isDense: true,
                            items: members
                                .map((m) => DropdownMenuItem(
                                      value: m.name,
                                      child: Text('Por: ${m.name}',
                                          style: const TextStyle(fontSize: 12)),
                                    ))
                                .toList(),
                            onChanged: (v) =>
                                setState(() => _selectedAuthor = v),
                          ),
                        const SizedBox(width: 6),
                        TextButton.icon(
                          style: TextButton.styleFrom(
                              visualDensity: VisualDensity.compact),
                          onPressed: () => showAdaptiveSheetOrDialog(
                            context: context,
                            child: const RealInvoiceScannerModal(),
                          ),
                          icon: const Icon(Icons.receipt_long, size: 16),
                          label: const Text('Factura XML',
                              style: TextStyle(fontSize: 12)),
                        ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _magicInputCtrl,
                        onSubmitted: _executeMagicInput,
                        decoration: const InputDecoration(
                          hintText:
                              'Escribe ej: "Sueldo 1500" o "Almuerzo 6.50 deuna"',
                          isDense: true,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    FilledButton(
                      onPressed: _savingQuick
                          ? null
                          : () => _executeMagicInput(_magicInputCtrl.text),
                      style: FilledButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 16, vertical: 14),
                      ),
                      child: const Icon(Icons.send, size: 18),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        AlertsCard(
          due: due,
          onPay: (p) => p.bill != null
              ? openBillPayment(context, ref, p.bill!)
              : p.loan != null
                  ? openLoanPayment(context, p.loan!)
                  : openInstallmentPayment(context, ref, p.installment!),
        ),
        const ShoppingCard(),
        const SizedBox(height: 18),

        // 3. HISTORIAL DE MOVIMIENTOS
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            const Text('Movimientos',
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
            Text('${filteredTx.length} registros',
                style: TextStyle(fontSize: 12, color: context.scheme.onSurfaceVariant)),
          ],
        ),
        const SizedBox(height: 8),
        if (txAuthors.length > 1) ...[
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              ChoiceChip(
                label: Text('Todos (${currency.format(expense)})'),
                selected: selectedMember == null,
                onSelected: (_) => ref
                    .read(selectedMemberFilterProvider.notifier)
                    .state = null,
              ),
              ...txAuthors.map((m) {
                final mSpent = monthTx
                    .where((t) => t.type == 2 && t.memberName == m)
                    .fold(0.0, (s, t) => s + t.amount);
                return ChoiceChip(
                  label: Text('$m (${currency.format(mSpent)})'),
                  selected: selectedMember == m,
                  onSelected: (_) =>
                      ref.read(selectedMemberFilterProvider.notifier).state = m,
                );
              }),
            ],
          ),
          const SizedBox(height: 8),
        ],
        if (allTx.isNotEmpty) ...[
          TextField(
            onChanged: (v) => ref.read(searchQueryProvider.notifier).state = v,
            decoration: const InputDecoration(
              hintText: 'Buscar por descripción, categoría o cuenta...',
              prefixIcon: Icon(Icons.search),
              isDense: true,
            ),
          ),
          const SizedBox(height: 10),
        ],
        if (filteredTx.isEmpty)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                children: [
                  Icon(Icons.inbox_outlined,
                      size: 40, color: context.scheme.onSurfaceVariant),
                  const SizedBox(height: 8),
                  const Text('Tu cuenta está limpia y lista para usar',
                      style: TextStyle(fontWeight: FontWeight.bold)),
                  const SizedBox(height: 4),
                  Text(
                    'Registra tu saldo inicial en la pestaña "Billeteras" o anota tu primer ingreso/gasto con el botón "+ Registrar".',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 12, color: context.scheme.onSurfaceVariant),
                  ),
                ],
              ),
            ),
          ),
        ...filteredTx.map((t) {
          final isInc = t.type == 1;
          final isTransfer = t.type == 3;
          final fgColor = isTransfer
              ? context.cashColors.transfer
              : (isInc ? context.cashColors.income : context.cashColors.expense);

          return Card(
            margin: const EdgeInsets.only(bottom: 8),
            clipBehavior: Clip.antiAlias,
            child: ListTile(
              onTap: () => showAdaptiveSheetOrDialog(
                  context: context, child: ManualTxFormModal(existing: t)),
              leading: CircleAvatar(
                backgroundColor: fgColor.withOpacity(0.12),
                child: Icon(
                  t.isPending
                      ? (t.sendError == null
                          ? Icons.schedule_send_outlined
                          : Icons.error_outline)
                      : isTransfer
                      ? Icons.swap_horiz
                      : (isInc ? Icons.arrow_downward : Icons.arrow_upward),
                  color: fgColor,
                  size: 18,
                ),
              ),
              title: Text(t.description,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.bold)),
              subtitle: Text(
                t.sendError != null
                    ? 'No se pudo enviar: ${t.sendError}'
                    : t.isPending
                        ? 'Por enviar • ${t.accountName}'
                        : isTransfer
                    ? '${t.accountName} → ${t.destinationAccountName ?? ""} • ${DateFormat("dd/MM HH:mm").format(t.date)}'
                    : '${DateFormat("dd/MM").format(t.date)} • ${t.categoryName} • ${t.accountName} • ${t.memberName}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 12),
              ),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '${isTransfer ? '⇄ ' : (isInc ? '+' : '-')}${currency.format(t.amount)}',
                    style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 14,
                        color: fgColor),
                  ),
                  IconButton(
                    tooltip: 'Eliminar movimiento y revertir saldo',
                    icon: Icon(Icons.delete_outline,
                        size: 18, color: context.scheme.onSurfaceVariant),
                    onPressed: () => _deleteTransactionAndRevertBalance(t),
                  ),
                ],
              ),
            ),
          );
        }),
      ],
    );
  }
}

class _BalancePill extends StatelessWidget {
  final IconData icon;
  final String label;
  final String amount;
  final bool highlight;

  const _BalancePill({
    required this.icon,
    required this.label,
    required this.amount,
    this.highlight = false,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: highlight
            ? context.scheme.primary
            : Theme.of(context).colorScheme.surface.withOpacity(0.85),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 18, color: highlight ? context.scheme.onPrimary : context.scheme.primary),
          const SizedBox(width: 8),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label,
                  style: TextStyle(
                      fontSize: 11,
                      color:
                          highlight ? context.scheme.onPrimary : context.scheme.onSurfaceVariant)),
              Text(amount,
                  style: TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 14,
                      color: highlight ? context.scheme.onPrimary : null)),
            ],
          ),
        ],
      ),
    );
  }
}
