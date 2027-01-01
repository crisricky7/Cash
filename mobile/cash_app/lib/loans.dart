import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import 'account_dialogs.dart';
import 'household_actions.dart';
import 'common_widgets.dart';
import 'language.dart';
import 'models.dart';
import 'money.dart';
import 'planning.dart';
import 'providers.dart';
import 'theme.dart';

// ============================================================================
// PRÉSTAMOS Y DEUDAS CON OTRAS PERSONAS
// ============================================================================

double _cents(double value) => (value * 100).round() / 100;

/// Como "Te deben $50.00 • Debes $20.00".
String loanSummary(List<AccountModel> loans) {
  final owedToUs =
      loans.where((l) => l.balance > 0).fold(0.0, (s, l) => s + l.balance);
  final weOwe =
      loans.where((l) => l.balance < 0).fold(0.0, (s, l) => s - l.balance);
  return [
    if (owedToUs > 0) tr('Te deben {}', [currency.format(owedToUs)]),
    if (weOwe > 0) tr('Debes {}', [currency.format(weOwe)]),
  ].join(' • ');
}

/// Anota que el hogar prestó [amount] a [person], o que lo recibió si [isDebt].
/// [account] es la cuenta de donde salió o a donde entró el dinero. Es null si el préstamo ya existía.
Future<void> recordLoan(HouseholdActions actions, List<AccountModel> loans,
    TxItem Function(String from, String to, String description, double amount) transfer,
    {required String person,
    required bool isDebt,
    required double amount,
    String? account,
    DateTime? dueDate}) async {
  final existing = loans
      .where((l) => l.name.toLowerCase() == person.toLowerCase())
      .firstOrNull;
  // La fecha de un préstamo ya saldado no vale para el nuevo.
  if (existing != null &&
      (existing.balance == 0 || dueDate != null) &&
      existing.dueDate != dueDate) {
    await actions.setDueDate(existing, dueDate);
  }
  if (account == null) {
    final change = isDebt ? -amount : amount;
    return existing == null
        ? actions.addAccount(person, AccountModel.loanType, change,
            dueDate: dueDate)
        : actions.updateAccount(existing, existing.name, existing.type,
            _cents(existing.balance + change));
  }
  // Si el segundo paso falla, queda sin saldo y el siguiente intento lo usa.
  if (existing == null) {
    await actions.addAccount(person, AccountModel.loanType, 0,
        dueDate: dueDate);
  }
  final name = existing?.name ?? person;
  await actions.addMovement(isDebt
      ? transfer(name, account, 'Préstamo de $name', amount)
      : transfer(account, name, 'Préstamo a $name', amount));
}

TxItem Function(String, String, String, double) _transferBy(
        RegisteredUser user) =>
    (from, to, description, amount) => TxItem(
        id: newLocalId(),
        description: description,
        amount: amount,
        type: 3,
        categoryName: 'Transferencia',
        accountName: from,
        destinationAccountName: to,
        memberName: user.fullName,
        date: DateTime.now());

/// Un pago de una tarjeta que se anota de otra forma también pasa su fecha al mes siguiente.
Future<void> moveCardDates(HouseholdActions actions,
    List<AccountModel> accounts, List<TxItem> movements) async {
  final payments = movements.where((t) => t.type == 3).toList()
    ..sort((a, b) => a.date.compareTo(b.date));
  for (final card in accounts) {
    if (!card.isCard || card.dueDate == null) continue;
    final due = payments
        .where((t) => t.destinationAccountName == card.name)
        .fold(card.dueDate!, (due, t) => dueAfterPayment(due, t.date));
    if (due != card.dueDate) await actions.setDueDate(card, due);
  }
}

/// Anota un abono de [loan], o el pago de una tarjeta.
Future<void> openLoanPayment(BuildContext context, AccountModel loan) =>
    showAdaptiveSheetOrDialog(context: context, child: _RepaymentForm(loan));

String _dateLabel(DateTime date) => DateFormat('dd/MM/yyyy').format(date);

/// Como "Vence el 25/12/2026".
String dueText(DateTime date, DateTime now) => tr('{} el {}', [
      date.isBefore(DateUtils.dateOnly(now)) ? tr('Venció') : tr('Vence'),
      _dateLabel(date)
    ]);

class LoansSection extends ConsumerWidget {
  const LoansSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final loans = ref.watch(loansProvider);
    final open = loans.where((l) => l.balance != 0).toList();
    final settled = loans.where((l) => l.balance == 0).toList();
    final small =
        TextStyle(fontSize: 12, color: context.scheme.onSurfaceVariant);

    final today = DateUtils.dateOnly(ref.watch(todayProvider));
    bool isLate(AccountModel loan) => loan.dueDate?.isBefore(today) ?? false;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 10,
          runSpacing: 8,
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(tr('2. Préstamos y Deudas'),
                style: const TextStyle(fontSize: 19, fontWeight: FontWeight.bold)),
            FilledButton.tonalIcon(
              onPressed: () => showAdaptiveSheetOrDialog(
                  context: context, child: const _LoanForm()),
              icon: const Icon(Icons.handshake_outlined, size: 18),
              label: Text(tr('+ Préstamo o Deuda')),
            ),
          ],
        ),
        const SizedBox(height: 8),
        if (open.isEmpty)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                  tr('Anota aquí el dinero que prestas o que te prestan. No cuenta como gasto ni como ingreso.'),
                  style: small),
            ),
          ),
        for (final loan in open)
          Card(
            margin: const EdgeInsets.only(bottom: 8),
            child: ItemTile(
              leading: Icon(
                  loan.balance > 0 ? Icons.call_received : Icons.call_made,
                  color: loan.balance > 0
                      ? context.cashColors.income
                      : context.cashColors.expense),
              title: Text(loan.name,
                  style: const TextStyle(fontWeight: FontWeight.bold)),
              subtitle: Text(
                [
                  loan.balance > 0
                      ? tr('Te debe {}', [currency.format(loan.balance)])
                      : tr('Le debes {}', [currency.format(-loan.balance)]),
                  if (loan.dueDate != null) dueText(loan.dueDate!, today),
                ].join(' • '),
                style: isLate(loan) ? TextStyle(color: context.scheme.error) : null,
              ),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  FilledButton.tonal(
                    onPressed: () => openLoanPayment(context, loan),
                    child: Text(loan.balance > 0 ? tr('Me pagó') : tr('Pagar')),
                  ),
                  PopupMenuButton<VoidCallback>(
                    tooltip: tr('Opciones de {}', [loan.name]),
                    onSelected: (action) => action(),
                    itemBuilder: (_) => [
                      PopupMenuItem(
                          value: () => showAdaptiveSheetOrDialog(
                              context: context, child: _LoanEditForm(loan)),
                          child: Text(tr('Corregir'))),
                      PopupMenuItem(
                          value: () => _settle(context, ref, loan),
                          child: Text(tr('Dar por saldado'))),
                    ],
                  ),
                ],
              ),
            ),
          ),
        if (settled.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 4, 4, 0),
            child: Text(tr('Saldados: {}', [settled.map((l) => l.name).join(', ')]),
                style: small),
          ),
      ],
    );
  }

  Future<void> _settle(
      BuildContext context, WidgetRef ref, AccountModel loan) async {
    final sure = await confirmAction(context,
        title: tr('Dar por saldado'),
        message:
            tr('Lo que falta ({}) queda en cero, sin cambiar tus cuentas. Si hubo un pago, anótalo con "{}".', [currency.format(loan.balance.abs()), loan.balance > 0 ? tr('Me pagó') : tr('Pagar')]),
        action: tr('Dar por saldado'));
    if (!sure || !context.mounted) return;
    await runAction(
        context,
        () => ref
            .read(householdActionsProvider)
            .updateAccount(loan, loan.name, loan.type, 0));
  }
}

/// La cuenta donde entra o sale el dinero. Null deja las cuentas como están, si [optional].
class _AccountField extends ConsumerWidget {
  final String label;
  final String? value;
  final bool optional;
  final String? except;
  final ValueChanged<String?> onChanged;
  const _AccountField(
      {required this.label,
      required this.value,
      required this.onChanged,
      this.except,
      this.optional = false});

  @override
  Widget build(BuildContext context, WidgetRef ref) =>
      DropdownButtonFormField<String?>(
        initialValue: value,
        isExpanded: true,
        decoration: InputDecoration(labelText: label),
        items: [
          if (optional)
            DropdownMenuItem(
                value: null,
                child: Text(tr('Ya existía, no cambiar mis cuentas'),
                    overflow: TextOverflow.ellipsis)),
          for (final a in ref.watch(moneyAccountsProvider))
            if (a.name != except)
              DropdownMenuItem(
                  value: a.name,
                  child: Text('${trFilled(a.name)} (${currency.format(a.balance)})',
                      overflow: TextOverflow.ellipsis)),
        ],
        onChanged: onChanged,
      );
}

/// Una fecha que se puede dejar vacía: el pago de un préstamo o de una tarjeta, o cuándo caduca un producto.
class DueDateField extends StatelessWidget {
  final DateTime? value;
  final ValueChanged<DateTime?> onChanged;

  /// Lo que dice sin fecha, y con ella. Si faltan, habla de un pago.
  final String? emptyLabel;
  final String Function(String date)? labelOf;
  const DueDateField(
      {required this.value,
      required this.onChanged,
      this.emptyLabel,
      this.labelOf});

  Future<void> _pick(BuildContext context) async {
    final today = DateUtils.dateOnly(DateTime.now());
    final picked = await showDatePicker(
      context: context,
      initialDate: value ?? today,
      // Una deuda anotada tarde puede haber vencido ya.
      firstDate: DateTime(2000),
      lastDate: DateTime(today.year + 40),
    );
    if (picked != null) onChanged(picked);
  }

  @override
  Widget build(BuildContext context) => Row(
        children: [
          Expanded(
            child: OutlinedButton.icon(
              onPressed: () => _pick(context),
              icon: const Icon(Icons.event),
              label: Text(value == null
                  ? emptyLabel ?? tr('Poner fecha de pago (opcional)')
                  : labelOf?.call(_dateLabel(value!)) ??
                      tr('Fecha de pago: {}', [_dateLabel(value!)])),
            ),
          ),
          if (value != null)
            IconButton(
                tooltip: tr('Quitar la fecha'),
                onPressed: () => onChanged(null),
                icon: const Icon(Icons.close)),
        ],
      );
}

InputDecoration get _amountDecoration => InputDecoration(
    labelText: tr('Monto (USD)'), prefixIcon: const Icon(Icons.attach_money));

/// Muestra [error] si no es null.
class _FormError extends StatelessWidget {
  final String? error;
  const _FormError(this.error);
  @override
  Widget build(BuildContext context) => error == null
      ? const SizedBox(height: 22)
      : Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Text(error!, style: TextStyle(color: context.scheme.error)));
}

class _LoanForm extends ConsumerStatefulWidget {
  const _LoanForm();
  @override
  ConsumerState<_LoanForm> createState() => _LoanFormState();
}

class _LoanFormState extends ConsumerState<_LoanForm> {
  final _personCtrl = TextEditingController();
  final _amountCtrl = TextEditingController();
  bool _isDebt = false;
  DateTime? _dueDate;
  String? _account;
  String? _error;

  @override
  void dispose() {
    _personCtrl.dispose();
    _amountCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final person = _personCtrl.text.trim();
    final amount = parseAmount(_amountCtrl.text) ?? 0;
    final user = ref.read(authSessionProvider);
    if (person.isEmpty || amount <= 0 || user == null) {
      setState(() => _error = tr('Escribe el nombre de la persona y el monto.'));
      return;
    }
    final saved = await runAction(
        context,
        () => recordLoan(ref.read(householdActionsProvider),
            ref.read(loansProvider), _transferBy(user),
            person: person, isDebt: _isDebt, amount: amount, account: _account, dueDate: _dueDate));
    if (saved && mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(tr('Nuevo préstamo o deuda'),
              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
          const SizedBox(height: 14),
          SegmentedButton<bool>(
            direction: segmentDirection(context),
            segments: [
              ButtonSegment(value: false, label: Text(tr('Me deben'))),
              ButtonSegment(value: true, label: Text(tr('Debo'))),
            ],
            selected: {_isDebt},
            onSelectionChanged: (v) => setState(() => _isDebt = v.first),
          ),
          const SizedBox(height: 14),
          TextField(
              controller: _personCtrl,
              textCapitalization: TextCapitalization.words,
              decoration: InputDecoration(
                  labelText: _isDebt ? tr('¿A quién le debes?') : tr('¿Quién te debe?'))),
          const SizedBox(height: 12),
          TextField(
              controller: _amountCtrl,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration: _amountDecoration),
          const SizedBox(height: 12),
          _AccountField(
              label: _isDebt ? tr('El dinero entró en') : tr('El dinero salió de'),
              value: _account,
              optional: true,
              onChanged: (v) => _account = v),
          const SizedBox(height: 12),
          DueDateField(
              value: _dueDate,
              onChanged: (v) => setState(() => _dueDate = v)),
          _FormError(_error),
          SaveButton(onPressed: _save, label: tr('Guardar')),
        ],
      );
}

class _RepaymentForm extends ConsumerStatefulWidget {
  final AccountModel loan;
  const _RepaymentForm(this.loan);
  @override
  ConsumerState<_RepaymentForm> createState() => _RepaymentFormState();
}

class _RepaymentFormState extends ConsumerState<_RepaymentForm> {
  late final _isDebt = widget.loan.balance < 0;
  late final _left = widget.loan.balance.abs();
  late final _amountCtrl = TextEditingController(text: _left.toStringAsFixed(2));
  late final _others = ref
      .read(moneyAccountsProvider)
      .where((a) => a.name != widget.loan.name);
  late String? _account =
      (_others.where((a) => !a.isCard).firstOrNull ?? _others.firstOrNull)
          ?.name;
  // Una tarjeta se paga cada mes.
  late DateTime? _dueDate = widget.loan.isCard && widget.loan.dueDate != null
      ? dueAfterPayment(widget.loan.dueDate!, ref.read(todayProvider))
      : widget.loan.dueDate;
  String? _error;

  @override
  void dispose() {
    _amountCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final amount = parseAmount(_amountCtrl.text) ?? 0;
    final user = ref.read(authSessionProvider);
    final account = _account;
    if (user == null || account == null) return;
    if (amount <= 0 || amount > _left) {
      setState(() => _error =
          tr('Escribe un monto de hasta {}. Un interés se anota aparte, como {}.', [currency.format(_left), _isDebt ? tr('gasto') : tr('ingreso')]));
      return;
    }
    final name = widget.loan.name;
    final transfer = _transferBy(user);
    final saved = await runAction(
        context,
        () async {
          final actions = ref.read(householdActionsProvider);
          // Primero la fecha. Si falla lo segundo, reintentar no repite el abono.
          if (_dueDate != widget.loan.dueDate) {
            await actions.setDueDate(widget.loan, _dueDate);
          }
          await actions.addMovement(_isDebt
              ? transfer(account, name, 'Abono a $name', amount)
              : transfer(name, account, 'Abono de $name', amount));
        });
    if (saved && mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
              widget.loan.isCard
                  ? tr('Pagar {}', [widget.loan.name])
                  : _isDebt
                      ? tr('Pagar a {}', [widget.loan.name])
                      : tr('{} me pagó', [widget.loan.name]),
              style:
                  const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
          const SizedBox(height: 14),
          TextField(
              controller: _amountCtrl,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration: _amountDecoration),
          const SizedBox(height: 12),
          _AccountField(
              label: _isDebt ? tr('Pagar desde') : tr('Recibir en'),
              value: _account,
              except: widget.loan.name,
              onChanged: (v) => _account = v),
          const SizedBox(height: 12),
          Text(
              widget.loan.isCard
                  ? tr('La próxima fecha de pago de la tarjeta:')
                  : tr('Si todavía queda algo por pagar, elige cuándo.'),
              style: TextStyle(
                  fontSize: 12, color: context.scheme.onSurfaceVariant)),
          const SizedBox(height: 6),
          DueDateField(
              value: _dueDate,
              onChanged: (v) => setState(() => _dueDate = v)),
          _FormError(_error),
          SaveButton(onPressed: _save, label: tr('Registrar abono')),
        ],
      );
}

class _LoanEditForm extends ConsumerStatefulWidget {
  final AccountModel loan;
  const _LoanEditForm(this.loan);
  @override
  ConsumerState<_LoanEditForm> createState() => _LoanEditFormState();
}

class _LoanEditFormState extends ConsumerState<_LoanEditForm> {
  late final _nameCtrl = TextEditingController(text: widget.loan.name);
  late final _amountCtrl =
      TextEditingController(text: widget.loan.balance.abs().toStringAsFixed(2));
  late DateTime? _dueDate = widget.loan.dueDate;
  String? _error;

  @override
  void dispose() {
    _nameCtrl.dispose();
    _amountCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final loan = widget.loan;
    final name = _nameCtrl.text.trim();
    final amount = parseAmount(_amountCtrl.text) ?? 0;
    if (name.isEmpty || amount <= 0) {
      setState(() => _error = tr('Escribe el nombre de la persona y el monto.'));
      return;
    }
    final saved = await runAction(
        context,
        () async {
          final actions = ref.read(householdActionsProvider);
          if (_dueDate != loan.dueDate) {
            await actions.setDueDate(loan, _dueDate);
          }
          await actions.updateAccount(
            loan,
            name,
            loan.type,
            // Sin cambios no se envía, para no deshacer un abono que otra persona acaba de anotar.
            amount == loan.balance.abs()
                ? null
                : loan.balance < 0
                    ? -amount
                    : amount);
        });
    if (saved && mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(tr('Corregir préstamo'),
              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
          const SizedBox(height: 14),
          TextField(
              controller: _nameCtrl,
              decoration: InputDecoration(labelText: tr('Persona'))),
          const SizedBox(height: 12),
          TextField(
              controller: _amountCtrl,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(
                  labelText: tr('Cuánto falta (USD)'),
                  helperText: tr('No cambia tus cuentas.'),
                  prefixIcon: const Icon(Icons.attach_money))),
          const SizedBox(height: 12),
          DueDateField(
              value: _dueDate,
              onChanged: (v) => setState(() => _dueDate = v)),
          _FormError(_error),
          SaveButton(onPressed: _save, label: tr('Guardar')),
        ],
      );
}
