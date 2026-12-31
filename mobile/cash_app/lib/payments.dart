import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'common_widgets.dart';
import 'household_actions.dart';
import 'household_cards.dart';
import 'language.dart';
import 'models.dart';
import 'money.dart';
import 'providers.dart';

/// Los pagos se abren desde el aviso de Hoy y desde cada lista.
void openBillPayment(
        BuildContext context, WidgetRef ref, RecurringBillModel bill) =>
    showAdaptiveSheetOrDialog(
      context: context,
      child: PayFromAccountForm(
        top: RecordedPayments(bill),
        title: bill.isIncome ? tr('Recibir {}', [bill.title]) : tr('Pagar {}', [bill.title]),
        isIncome: bill.isIncome,
        amount: bill.amount,
        suggestedCategory: bill.category,
        onPay: (account, category, amount) => ref
            .read(householdActionsProvider)
            .payBill(bill, account, category, amount),
      ),
    );

void openInstallmentPayment(
        BuildContext context, WidgetRef ref, CreditInstallmentModel item) =>
    showAdaptiveSheetOrDialog(
      context: context,
      child: PayFromAccountForm(
        title: tr('Pagar cuota {}/{}', [item.paidMonths + 1, item.totalMonths]),
        amount: item.nextQuota,
        amountIsFixed: true,
        onPay: (account, category, amount) => ref
            .read(householdActionsProvider)
            .payInstallment(item, account, category),
      ),
    );

/// Pide de qué cuenta sale un pago, para que quede como gasto y baje el saldo.
class PayFromAccountForm extends ConsumerStatefulWidget {
  final String title;
  final double amount;
  final bool amountIsFixed;
  final String? suggestedCategory;
  final bool isIncome;
  final Widget? top;
  final Future<void> Function(String account, String category, double amount)
      onPay;

  const PayFromAccountForm({
    super.key,
    required this.title,
    required this.amount,
    this.amountIsFixed = false,
    this.suggestedCategory,
    this.isIncome = false,
    this.top,
    required this.onPay,
  });

  @override
  ConsumerState<PayFromAccountForm> createState() => _PayFromAccountFormState();
}

class _PayFromAccountFormState extends ConsumerState<PayFromAccountForm> {
  late final _amountCtrl =
      TextEditingController(
          text: widget.amount > 0 ? widget.amount.toStringAsFixed(2) : '');
  String? _account;
  String? _category;
  bool _saving = false;

  @override
  void dispose() {
    _amountCtrl.dispose();
    super.dispose();
  }

  Future<void> _pay() async {
    final user = ref.read(authSessionProvider);
    final amount =
        widget.amountIsFixed ? widget.amount : parseAmount(_amountCtrl.text);
    if (_saving ||
        user == null ||
        _account == null ||
        _category == null ||
        amount == null ||
        amount <= 0) return;
    setState(() => _saving = true);
    final saved = await runAction(
        context, () => widget.onPay(_account!, _category!, amount));
    if (!mounted) return;
    setState(() => _saving = false);
    if (saved) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final accounts = ref.watch(moneyAccountsProvider);
    final categories =
        ref
        .watch(categoriesProvider)
        .where((c) => c.type == (widget.isIncome ? 1 : 2))
        .toList();
    _account ??= accounts.firstOrNull?.name;
    _category ??= (categories
                .where((c) =>
                    widget.suggestedCategory != null &&
                    c.name.startsWith(widget.suggestedCategory!))
                .firstOrNull ??
            categories.firstOrNull)
        ?.name;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(widget.title,
            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
        const SizedBox(height: 14),
        if (widget.top != null) widget.top!,
        TextField(
          controller: _amountCtrl,
          enabled: !widget.amountIsFixed,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(
            labelText: tr('Monto (USD)'),
            prefixIcon: const Icon(Icons.attach_money),
          ),
        ),
        const SizedBox(height: 12),
        DropdownButtonFormField<String>(
          initialValue: _account,
          isExpanded: true,
          decoration: InputDecoration(
              labelText: widget.isIncome ? tr('Recibir en') : tr('Pagar desde')),
          items: accounts
              .map((a) => DropdownMenuItem(
                    value: a.name,
                    child: Text('${trFilled(a.name)} (${currency.format(a.balance)})',
                        overflow: TextOverflow.ellipsis),
                  ))
              .toList(),
          onChanged: (v) => setState(() => _account = v),
        ),
        const SizedBox(height: 12),
        DropdownButtonFormField<String>(
          initialValue: _category,
          isExpanded: true,
          decoration: InputDecoration(labelText: tr('Categoría')),
          items: categories
              .map((c) => DropdownMenuItem(
                    value: c.name,
                    child: Text(trFilled(c.name), overflow: TextOverflow.ellipsis),
                  ))
              .toList(),
          onChanged: (v) => setState(() => _category = v),
        ),
        const SizedBox(height: 22),
        FilledButton(
          onPressed: _saving ? null : _pay,
          child: Text(widget.isIncome ? tr('Registrar ingreso') : tr('Registrar pago')),
        ),
      ],
    );
  }
}
