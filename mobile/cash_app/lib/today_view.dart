import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'account_dialogs.dart';
import 'api_client.dart';
import 'app_name.dart';
import 'backup.dart';
import 'household_actions.dart';
import 'household_cards.dart';
import 'invoice_view.dart';
import 'language.dart';
import 'loans.dart';
import 'models.dart';
import 'money.dart';
import 'movements_view.dart';
import 'payments.dart';
import 'planning.dart';
import 'providers.dart';
import 'shopping_view.dart';
import 'theme.dart';
import 'updates.dart';
import 'upkeep_view.dart';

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
        SnackBar(
          content: Text(
              tr('Escribe concepto y monto. Ejemplo: "Almuerzo 8.50 deuna" o "Sueldo 1200"')),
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

  @override
  Widget build(BuildContext context) {
    final accounts = ref.watch(moneyAccountsProvider);
    final allTx = ref.watch(transactionsListProvider);
    final bills = ref.watch(recurringBillsProvider);
    final installments = ref.watch(installmentsProvider);
    final members = ref.watch(householdMembersProvider);
    final isFamily = ref.watch(isFamilyModeProvider);

    if (members.isNotEmpty &&
        (_selectedAuthor == null ||
            !members.any((m) => m.name == _selectedAuthor))) {
      _selectedAuthor = members.first.name;
    }

    // Lo que se debe en tarjetas ya se gastó.
    final totalBalance = accounts.fold(0.0, (s, a) => s + a.money);
    final cardDebt =
        accounts.where((a) => a.isCard).fold(0.0, (s, a) => s - a.money);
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

    final due = duePayments(bills, installments, allTx, now,
        loans: ref.watch(debtsProvider));
    final pendingPayments = due
        .where((p) => !p.isIncome && !(p.loan?.isCard ?? false))
        .fold(0.0, (s, p) => s + p.amount);
    final freeMonthMoney =
        (totalBalance - pendingPayments).clamp(0.0, double.infinity);

    final daysInMonth = DateUtils.getDaysInMonth(now.year, now.month);
    final remainingDays = (daysInMonth - now.day + 1).clamp(1, 31);
    final safeToSpendToday = freeMonthMoney / remainingDays;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 104),
      children: [
        const NewVersionCard(),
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
                          tr('Disponible para gastar hoy{} ' '({}):', [isFamily ? tr(' en familia') : '', remainingDays == 1 ? tr('último día del mes') : tr('quedan {} días', [remainingDays])]),
                          style: const TextStyle(
                              fontSize: 13, fontWeight: FontWeight.w600),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          currency.format(safeToSpendToday),
                          style: const TextStyle(
                              fontSize: 36, fontWeight: FontWeight.bold),
                        ),
                        if (pendingPayments + cardDebt > 0)
                          Text(
                              cardDebt == 0
                                  ? tr('Ya descuenta {} de pagos de este mes', [currency.format(pendingPayments)])
                                  : pendingPayments == 0
                                      ? tr('Ya descuenta {} que debes en tarjetas', [currency.format(cardDebt)])
                                      : tr('Ya descuenta {} de pagos de este mes y {} que debes en tarjetas', [currency.format(pendingPayments), currency.format(cardDebt)]),
                              style: const TextStyle(fontSize: 12)),
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 12,
                          children: [
                            Text(tr('▲ Ingresos del mes: {}', [currency.format(income)]),
                                style: TextStyle(
                                    color: context.cashColors.income,
                                    fontWeight: FontWeight.bold,
                                    fontSize: 12)),
                            Text(tr('▼ Gastos del mes: {}', [currency.format(expense)]),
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
                          Text(tr('Patrimonio Total'),
                              style: const TextStyle(
                                  fontSize: 11, fontWeight: FontWeight.bold)),
                          Text(currency.format(netWorth),
                              style: TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.bold,
                                  color: context.scheme.primary)),
                          Text(tr('Tasa Ahorro: {}%', [savingsRate.toStringAsFixed(0)]),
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
                      label: tr('Bancos y Ahorros'),
                      amount: currency.format(bankBalance),
                    ),
                    _BalancePill(
                      icon: Icons.qr_code_2,
                      label: tr('Saldo Billetera Digital'),
                      amount: currency.format(digitalWalletBalance),
                      highlight: true,
                    ),
                    _BalancePill(
                      icon: Icons.payments_outlined,
                      label: tr('Efectivo Disponible'),
                      amount: currency.format(cashBalance),
                    ),
                    if (cardDebt > 0)
                      _BalancePill(
                        icon: Icons.credit_card,
                        label: tr('Debes en Tarjetas'),
                        amount: currency.format(cardDebt),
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
                        Flexible(
                          child: Text(
                            tr('Registro Rápido en 1 Línea'),
                            style: TextStyle(
                                fontWeight: FontWeight.bold, fontSize: 14),
                          ),
                        ),
                      ],
                    ),
                    Wrap(
                      spacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        if (!AppConfig.isShared && isFamily && members.isNotEmpty)
                          DropdownButton<String>(
                            value: _selectedAuthor,
                            underline: const SizedBox.shrink(),
                            items: members
                                .map((m) => DropdownMenuItem(
                                      value: m.name,
                                      child: Text(tr('Por: {}', [m.name]),
                                          style: const TextStyle(fontSize: 12)),
                                    ))
                                .toList(),
                            onChanged: (v) =>
                                setState(() => _selectedAuthor = v),
                          ),
                        TextButton.icon(
                          onPressed: () => openInvoice(context),
                          icon: const Icon(Icons.receipt_long, size: 16),
                          label: Text(tr('Factura'),
                              style: const TextStyle(fontSize: 12)),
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
                        decoration: InputDecoration(
                          hintText:
                              tr('Escribe ej: "Sueldo 1500" o "Almuerzo 6.50 deuna"'),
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
                      child: Icon(Icons.send, size: 18, semanticLabel: tr('Registrar')),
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
        const BackupReminder(),
        const ShoppingCard(),
        const UpkeepCard(),
        const SizedBox(height: 18),

        // 3. ÚLTIMOS MOVIMIENTOS
        Text(tr('Últimos movimientos'),
            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
        const SizedBox(height: 8),
        if (allTx.isEmpty)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                children: [
                  Icon(Icons.inbox_outlined,
                      size: 40, color: context.scheme.onSurfaceVariant),
                  const SizedBox(height: 8),
                  Text(tr('Tu cuenta está limpia y lista para usar'),
                      style: const TextStyle(fontWeight: FontWeight.bold)),
                  const SizedBox(height: 4),
                  Text(
                    tr('Registra tu saldo inicial en la pestaña "Billeteras" o anota tu primer ingreso/gasto con el botón "+ Registrar".'),
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 12, color: context.scheme.onSurfaceVariant),
                  ),
                  if (ref.watch(canRestoreProvider)) ...[
                    const SizedBox(height: 12),
                    Text(
                      tr('¿Ya usabas {} en otro dispositivo o navegador? Trae tus datos con una copia.', [appName]),
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 12, color: context.scheme.onSurfaceVariant),
                    ),
                    const RestoreButton(),
                  ],
                ],
              ),
            ),
          )
        else ...[
          // Lo que falta por enviar va primero, aunque su fecha sea vieja.
          for (final t in [
            ...allTx.where((t) => t.isPending).take(20),
            ...allTx.where((t) => !t.isPending).take(8)
          ])
            MovementTile(t, key: ValueKey(t.id)),
          OutlinedButton.icon(
            onPressed: () => openMovements(context),
            icon: const Icon(Icons.manage_search),
            label: Text(tr('Buscar y ver todos')),
          ),
        ],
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
