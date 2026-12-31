
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'bank_import.dart';
import 'common_widgets.dart';
import 'household_actions.dart';
import 'language.dart';
import 'loans.dart';
import 'models.dart';
import 'money.dart';
import 'movements.dart';
import 'movements_view.dart';
import 'month_report.dart';
import 'payments.dart';
import 'planning.dart';
import 'providers.dart';
import 'reminders.dart';
import 'theme.dart';

// ============================================================================
// PESTAÑA 2: BILLETERAS, CUENTAS (EDITAR/CREAR/BORRAR), PAGOS FIJOS Y RUBROS
// ============================================================================
class WalletsAndCatalogsView extends ConsumerWidget {
  const WalletsAndCatalogsView({super.key});

  void _openAccountForm(BuildContext context,
      {String defaultType = 'Billetera Digital', AccountModel? existing}) {
    showAdaptiveSheetOrDialog(
      context: context,
      child: _AccountCrudForm(defaultType: defaultType, existing: existing),
    );
  }

  void _openAddCategoryModal(BuildContext context, {int defaultType = 2}) {
    showAdaptiveSheetOrDialog(
      context: context,
      child: _AddCategoryForm(defaultType: defaultType),
    );
  }

  void _openAddRecurringBillModal(BuildContext context) {
    showAdaptiveSheetOrDialog(
      context: context,
      child: const _AddRecurringBillForm(),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(authSessionProvider);
    final accounts = ref.watch(moneyAccountsProvider);
    final categories = ref.watch(categoriesProvider);
    final bills = ref.watch(recurringBillsProvider);
    final allTx = ref.watch(transactionsListProvider);
    final now = ref.watch(todayProvider);
    final monthTx = transactionsInMonth(allTx, now);
    final expenseCats = categories.where((c) => c.type == 2).toList();
    final incomeCats = categories.where((c) => c.type == 1).toList();

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 104),
      children: [
        // 1. CUENTAS BANCARIAS Y BILLETERAS DIGITALES (CREAR, EDITAR SALDO Y BORRAR)
        Wrap(
          spacing: 10,
          runSpacing: 10,
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(tr('1. Cuentas y Billeteras Digitales'),
                style: const TextStyle(fontSize: 19, fontWeight: FontWeight.bold)),
            Wrap(
              spacing: 8,
              children: [
                FilledButton.tonalIcon(
                  onPressed: () => _openAccountForm(context,
                      defaultType: 'Billetera Digital'),
                  icon: const Icon(Icons.qr_code_2, size: 18),
                  label: Text(tr('+ Billetera Digital')),
                ),
                FilledButton.icon(
                  onPressed: () =>
                      _openAccountForm(context, defaultType: 'Banco'),
                  icon: const Icon(Icons.account_balance_outlined, size: 18),
                  label: Text(tr('+ Cuenta')),
                ),
              ],
            ),
          ],
        ),
        const SizedBox(height: 10),
        ...accounts.map((a) {
          final isDigital = a.type == 'Billetera Digital';
          return Card(
            margin: const EdgeInsets.only(bottom: 8),
            clipBehavior: Clip.antiAlias,
            child: ItemTile(
              onTap: () =>
                  openMovements(context, MovementFilter(account: a.name)),
              leading: CircleAvatar(
                backgroundColor: isDigital ? context.scheme.primary : null,
                foregroundColor: isDigital ? context.scheme.onPrimary : null,
                child: Icon(getAccountTypeIcon(a.type), size: 20),
              ),
              title: Text(trFilled(a.name),
                  style: const TextStyle(fontWeight: FontWeight.bold)),
              subtitle: Text(a.isCard
                  ? [
                      if (a.balance > 0)
                        tr('{} a tu favor, que no se suman a tu dinero', [currency.format(a.balance)])
                      else if (a.balance == 0)
                        tr('No debes nada')
                      else ...[
                        tr('Debes {}', [currency.format(-a.balance)]),
                        if (a.dueDate != null) dueText(a.dueDate!, now),
                      ],
                    ].join(' • ')
                  : tr('Tipo: {} • Saldo: {}', [trFilled(a.type), currency.format(a.balance)])),
              trailing: a.isCard && a.balance < 0 ? Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  FilledButton.tonal(
                    onPressed: () => openLoanPayment(context, a),
                    child: Text(tr('Pagar')),
                  ),
                  EditMenu(
                    onEdit: () => _openAccountForm(context, existing: a),
                    onDelete: accounts.length <= 1 || user == null
                        ? null
                        : () => runAction(context, () => ref.read(householdActionsProvider).deleteAccount(a)),
                  ),
                ],
              ) : Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    tooltip: tr('Editar cuenta'),
                    icon: Icon(Icons.edit_outlined, color: context.scheme.primary),
                    onPressed: () => _openAccountForm(context,
                        defaultType: a.type, existing: a),
                  ),
                  IconButton(
                    tooltip: tr('Eliminar cuenta'),
                    icon: Icon(Icons.delete_outline, color: context.scheme.error),
                    onPressed: accounts.length <= 1 || user == null
                        ? null
                        : () => runAction(context, () => ref.read(householdActionsProvider).deleteAccount(a)),
                  ),
                ],
              ),
            ),
          );
        }),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: () => showAdaptiveSheetOrDialog(
                context: context, child: const BankImportForm()),
            icon: const Icon(Icons.upload_file, size: 18),
            label: Text(tr('Traer movimientos del banco')),
          ),
        ),
        const SizedBox(height: 22),
        const LoansSection(),
        const SizedBox(height: 22),

        // 2. PAGOS FIJOS DEL MES (CREAR, MARCAR PAGADO Y BORRAR)
        Wrap(
          spacing: 10,
          runSpacing: 8,
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(tr('3. Pagos e Ingresos Fijos'),
                style: const TextStyle(fontSize: 19, fontWeight: FontWeight.bold)),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                FilledButton.tonalIcon(
                  onPressed: () => _openAddRecurringBillModal(context),
                  icon: const Icon(Icons.add_alarm, size: 18),
                  label: Text(tr('+ Nuevo Pago Fijo')),
                ),
                FilledButton.tonalIcon(
                  onPressed: () => showAdaptiveSheetOrDialog(
                      context: context,
                      child: const _AddRecurringBillForm(isIncome: true)),
                  icon: const Icon(Icons.event_repeat, size: 18),
                  label: Text(tr('+ Ingreso Fijo')),
                ),
              ],
            ),
          ],
        ),
        const SizedBox(height: 8),
        const RemindersSwitch(),
        if (bills.isEmpty)
          Card(
            child: Padding(
              padding: EdgeInsets.all(16),
              child: Text(
                tr('No tienes pagos fijos configurados. Agrega internet, luz, arriendo o colegiaturas con "+ Nuevo Pago Fijo", y tu sueldo con "+ Ingreso Fijo".'),
                style: TextStyle(fontSize: 12, color: context.scheme.onSurfaceVariant),
              ),
            ),
          ),
        ...bills.map((b) => Card(
              margin: const EdgeInsets.only(bottom: 8),
              child: ItemTile(
                leading: Icon(b.isPaidIn(now) ? Icons.check_circle : b.isDueIn(now) ? Icons.schedule : Icons.event_outlined,
                    color: b.isPaidIn(now) ? context.cashColors.done : b.isDueIn(now) ? context.cashColors.waiting : null),
                title: Text(b.title,
                    style: const TextStyle(fontWeight: FontWeight.bold)),
                subtitle: Text(_billDetails(b, now)),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (b.isPaidIn(now))
                      Chip(label: Text(b.isIncome ? tr('Recibido') : tr('Pagado')))
                    else if (b.isDueIn(now))
                      FilledButton.tonal(
                        onPressed: () => openBillPayment(context, ref, b),
                        child: Text(b.isIncome ? tr('Recibir') : tr('Pagar')),
                      ),
                    EditMenu(
                      onEdit: () => showAdaptiveSheetOrDialog(
                          context: context,
                          child: _AddRecurringBillForm(existing: b)),
                      onDelete: () => runAction(context, () => ref.read(householdActionsProvider).deleteBill(b)),
                    ),
                  ],
                ),
              ),
            )),
        const SizedBox(height: 22),

        // 3. RUBROS DE GASTO
        Wrap(
          spacing: 10,
          runSpacing: 8,
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(tr('4. Tipos de Gastos y Presupuestos Mensuales'),
                style: const TextStyle(fontSize: 19, fontWeight: FontWeight.bold)),
            FilledButton.tonalIcon(
              onPressed: () => _openAddCategoryModal(context, defaultType: 2),
              icon: const Icon(Icons.category_outlined, size: 18),
              label: Text(tr('+ Rubro de Gasto')),
            ),
          ],
        ),
        const SizedBox(height: 10),
        ...expenseCats.map((c) {
          final spent = monthTx
              .where((t) => t.type == 2 && t.categoryName == c.name)
              .fold(0.0, (s, t) => s + t.amount);
          final progress = c.monthlyBudget > 0
              ? (spent / c.monthlyBudget).clamp(0.0, 1.0)
              : 0.0;
          return Card(
            margin: const EdgeInsets.only(bottom: 8),
            clipBehavior: Clip.antiAlias,
            child: ListTile(
              onTap: () => openMovements(
                  context, MovementFilter.month(now, category: c.name)),
              // The amounts go below a name that needs the whole line.
              title: Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                children: [
                  Text(trFilled(c.name),
                      style: const TextStyle(fontWeight: FontWeight.bold)),
                  Text(
                      c.monthlyBudget > 0
                          ? '${currency.format(spent)} / ${currency.format(c.monthlyBudget)}'
                          : tr('{}, sin tope', [currency.format(spent)]),
                      style: const TextStyle(fontSize: 12)),
                ],
              ),
              subtitle: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const SizedBox(height: 6),
                  LinearProgressIndicator(
                    value: progress,
                    minHeight: 7,
                    borderRadius: BorderRadius.circular(4),
                    color: progress > 0.85 ? context.scheme.error : null,
                  ),
                  const SizedBox(height: 4),
                  Text(trFilled(c.bucket503020), style: const TextStyle(fontSize: 11)),
                ],
              ),
              trailing: EditMenu(
                onEdit: () => showAdaptiveSheetOrDialog(
                    context: context, child: _AddCategoryForm(existing: c)),
                onDelete: expenseCats.length <= 1 || user == null
                    ? null
                    : () => runAction(context, () => ref.read(householdActionsProvider).deleteCategory(c)),
              ),
            ),
          );
        }),
        const SizedBox(height: 22),

        // 4. RUBROS DE INGRESO
        Wrap(
          spacing: 10,
          runSpacing: 8,
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(tr('5. Tipos de Ingresos'),
                style: const TextStyle(fontSize: 19, fontWeight: FontWeight.bold)),
            FilledButton.tonalIcon(
              onPressed: () => _openAddCategoryModal(context, defaultType: 1),
              icon: const Icon(Icons.category_outlined, size: 18),
              label: Text(tr('+ Rubro de Ingreso')),
            ),
          ],
        ),
        const SizedBox(height: 10),
        ...incomeCats.map((c) => Card(
              margin: const EdgeInsets.only(bottom: 8),
              child: ItemTile(
                leading: CircleAvatar(
                  backgroundColor: context.cashColors.income.withOpacity(0.12),
                  child: Icon(Icons.trending_up,
                      color: context.cashColors.income, size: 18),
                ),
                title: Text(trFilled(c.name),
                    style: const TextStyle(fontWeight: FontWeight.bold)),
                trailing: EditMenu(
                onEdit: () => showAdaptiveSheetOrDialog(
                    context: context, child: _AddCategoryForm(existing: c)),
                onDelete: incomeCats.length <= 1 || user == null
                    ? null
                    : () => runAction(context, () => ref.read(householdActionsProvider).deleteCategory(c)),
              ),
              ),
            )),
      ],
    );
  }
}

class _AccountCrudForm extends ConsumerStatefulWidget {
  final String defaultType;
  final AccountModel? existing;

  const _AccountCrudForm({required this.defaultType, this.existing});

  @override
  ConsumerState<_AccountCrudForm> createState() => _AccountCrudFormState();
}

class _AccountCrudFormState extends ConsumerState<_AccountCrudForm> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _balanceCtrl;
  late String _selectedType;
  late String _initialBalance = _shown(widget.existing?.balance ?? 0);
  late DateTime? _dueDate = widget.existing?.dueDate;
  String? _balanceError;

  bool get _isCard => _selectedType == AccountModel.cardType;

  // De una tarjeta se escribe lo que se debe, sin el signo menos.
  String _shown(double balance) =>
      (_isCard ? 0 - balance : balance).toStringAsFixed(2);

  void _changeType(String type) => setState(() {
        final isUnchanged = _balanceCtrl.text == _initialBalance;
        _selectedType = type;
        // El saldo guardado es el mismo, aunque ahora se muestre como deuda.
        _initialBalance = _shown(widget.existing?.balance ?? 0);
        if (isUnchanged) _balanceCtrl.text = _initialBalance;
      });

  @override
  void initState() {
    super.initState();
    _selectedType = widget.existing?.type ?? widget.defaultType;
    _nameCtrl =
        TextEditingController(text: trFilled(widget.existing?.name ?? ''));
    _balanceCtrl = TextEditingController(text: _initialBalance);
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(authSessionProvider);
    final isDigital = _selectedType == 'Billetera Digital';

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          widget.existing != null
              ? tr('Editar Cuenta / Billetera')
              : tr('Nueva Cuenta o Billetera Digital'),
          style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 16),
        DropdownButtonFormField<String>(
          value: _selectedType,
          isExpanded: true,
          decoration: InputDecoration(labelText: tr('Opción de Saldo / Tipo')),
          items: [
            'Billetera Digital',
            'Banco',
            'Efectivo',
            'Tarjeta de Crédito',
            'Ahorro',
            'Cooperativa'
          ].map((t) => DropdownMenuItem(value: t, child: Text(trFilled(t)))).toList(),
          onChanged: (v) => _changeType(v!),
        ),
        const SizedBox(height: 14),
        TextField(
          controller: _nameCtrl,
          decoration: InputDecoration(
            labelText: isDigital
                ? tr('Nombre de la Billetera Digital')
                : tr('Nombre de la Cuenta'),
            hintText: isDigital
                ? tr('Ej. Payphone, Deuna, Peigo...')
                : tr('Ej. Banco Pichincha, Produbanco...'),
          ),
        ),
        const SizedBox(height: 14),
        TextField(
          controller: _balanceCtrl,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(
            errorText: _balanceError,
            labelText: _isCard
                ? tr('Lo que debes hoy (USD)')
                : tr('Saldo Disponible Actual (USD)'),
            helperText: _isCard
                ? tr('No es el cupo. Si anotas compras en cuotas en Copiloto, no las sumes aquí.')
                : null,
            helperMaxLines: 3,
            prefixIcon: const Icon(Icons.attach_money),
          ),
        ),
        if (_isCard) ...[
          const SizedBox(height: 14),
          DueDateField(
              value: _dueDate, onChanged: (v) => setState(() => _dueDate = v)),
        ],
        const SizedBox(height: 22),
        FormButtons(
          save: SaveButton(
            label: tr('Guardar'),
            onPressed: () async {
              final name =
                  corrected(widget.existing?.name, _nameCtrl.text.trim());
              final typed = parseAmount(_balanceCtrl.text);
              if (name.isEmpty || user == null) return;
              if (typed == null) {
                setState(() => _balanceError = tr('Escribe un saldo válido.'));
                return;
              }
              final balance = _isCard ? 0 - typed : typed;
              final dueDate = _isCard ? _dueDate : null;
              final existing = widget.existing;
              final actions = ref.read(householdActionsProvider);
              final saved = await runAction(context, () async {
                if (existing == null) {
                  return actions.addAccount(name, _selectedType, balance,
                      dueDate: dueDate);
                }
                if (dueDate != existing.dueDate) {
                  await actions.setDueDate(existing, dueDate);
                }
                await actions.updateAccount(
                    existing,
                    name,
                    _selectedType,
                    // Sin cambios no se envía, para no deshacer un movimiento que otra persona acaba de anotar.
                    _balanceCtrl.text == _initialBalance ? null : balance);
              });
              if (saved && context.mounted) Navigator.pop(context);
            },
          ),
        ),
      ],
    );
  }
}

class _AddRecurringBillForm extends ConsumerStatefulWidget {
  final RecurringBillModel? existing;
  final bool isIncome;
  const _AddRecurringBillForm({this.existing, this.isIncome = false});
  @override
  ConsumerState<_AddRecurringBillForm> createState() =>
      _AddRecurringBillFormState();
}

class _AddRecurringBillFormState extends ConsumerState<_AddRecurringBillForm> {
  late final _existing = widget.existing;
  late final _isIncome = _existing?.isIncome ?? widget.isIncome;
  late final _titleCtrl = TextEditingController(text: _existing?.title);
  late final _amountCtrl =
      TextEditingController(text: _existing?.amount.toStringAsFixed(2));
  late final _dueDayCtrl =
      TextEditingController(text: '${_existing?.dueDay ?? 10}');
  late String? _category = _existing?.category;
  late int _everyMonths = _existing?.everyMonths ?? 1;
  late int _dueMonth = (_existing?.everyMonths ?? 1) > 1
      ? _existing!.dueMonth
      : ref.read(todayProvider).month;

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(authSessionProvider);
    final categories =
        ref
        .watch(categoriesProvider)
        .where((c) => c.type == (_isIncome ? 1 : 2))
        .toList();
    if (!categories.any((c) => c.name == _category)) _category = null;
    _category ??= (categories
                .where((c) => c.name.startsWith(_isIncome ? 'Sueldo' : 'Servicios'))
                .firstOrNull ??
            categories.firstOrNull)
        ?.name;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
            _existing == null
                ? (_isIncome
                    ? tr('Nuevo ingreso fijo')
                    : tr('Nuevo pago fijo'))
                : (_isIncome ? tr('Editar ingreso fijo') : tr('Editar pago fijo')),
            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
        const SizedBox(height: 14),
        TextField(
          controller: _titleCtrl,
          decoration: InputDecoration(
            labelText: _isIncome
                ? tr('Concepto (Ej. Sueldo o pensión)')
                : tr('Concepto (Ej. Internet, Arriendo, Seguro)'),
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _amountCtrl,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(
            labelText: tr('Monto de cada pago (USD)'),
            prefixIcon: const Icon(Icons.attach_money),
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _dueDayCtrl,
          keyboardType: TextInputType.number,
          decoration: InputDecoration(
            labelText: _isIncome
                ? tr('Día del mes en que llega (1 al 31)')
                : tr('Día de vencimiento del mes (1 al 31)'),
            prefixIcon: const Icon(Icons.calendar_today),
          ),
        ),
        const SizedBox(height: 12),
        DropdownButtonFormField<int>(
          initialValue: _everyMonths,
          isExpanded: true,
          decoration: InputDecoration(labelText: tr('Se repite')),
          items: [
            for (final n in RecurringBillModel.frequencies)
              DropdownMenuItem(value: n, child: Text(_frequencyName(n)))
          ],
          onChanged: (v) => setState(() => _everyMonths = v!),
        ),
        if (_everyMonths > 1) ...[
          const SizedBox(height: 12),
          DropdownButtonFormField<int>(
            initialValue: _dueMonth,
            isExpanded: true,
            decoration: InputDecoration(
                labelText: _everyMonths == 12
                    ? tr('Mes')
                    : tr('Uno de los meses en que toca')),
            items: [
              for (var m = 1; m <= 12; m++)
                DropdownMenuItem(value: m, child: Text(trFilled(monthNames[m - 1])))
            ],
            onChanged: (v) => setState(() => _dueMonth = v!),
          ),
        ],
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
        FormButtons(
          save: SaveButton(
            label: _isIncome ? tr('Guardar ingreso fijo') : tr('Guardar Pago Fijo'),
            onPressed: () async {
              final amt = parseAmount(_amountCtrl.text) ?? 0.0;
              final day = (int.tryParse(_dueDayCtrl.text) ?? 10).clamp(1, 31);
              if (_titleCtrl.text.trim().isEmpty ||
                  amt <= 0 ||
                  _category == null ||
                  user == null) return;
              final title = _titleCtrl.text.trim();
              final actions = ref.read(householdActionsProvider);
              final saved = await runAction(
                context,
                () => _existing != null
                    ? actions.updateBill(_existing.copyWith(
                        title: title,
                        category: _category,
                        amount: amt,
                        dueDay: day,
                        everyMonths: _everyMonths,
                        dueMonth: _dueMonth))
                    : actions.addBill(RecurringBillModel(
                        id: newLocalId(),
                        title: title,
                        category: _category!,
                        amount: amt,
                        dueDay: day,
                        isIncome: _isIncome,
                        everyMonths: _everyMonths,
                        dueMonth: _dueMonth,
                      )),
              );
              if (saved && context.mounted) Navigator.pop(context);
            },
          ),
        ),
      ],
    );
  }
}

class _AddCategoryForm extends ConsumerStatefulWidget {
  final int defaultType;
  final CategoryModel? existing;
  const _AddCategoryForm({this.defaultType = 2, this.existing});

  @override
  ConsumerState<_AddCategoryForm> createState() => _AddCategoryFormState();
}

class _AddCategoryFormState extends ConsumerState<_AddCategoryForm> {
  static const _buckets = [
    'Necesidades (50%)',
    'Deseos / Estilo de Vida (30%)',
    'Ahorro / Deudas (20%)',
  ];

  late final _existing = widget.existing;
  late final _nameCtrl =
      TextEditingController(text: trFilled(_existing?.name ?? ''));
  late final _budgetCtrl = TextEditingController(
      text: _existing?.monthlyBudget.toStringAsFixed(2) ??
          (widget.defaultType == 2 ? '200' : '0'));
  late int _selectedType = _existing?.type ?? widget.defaultType;
  late String _selectedBucket = _buckets.firstWhere(
      (b) => b == _existing?.bucket503020,
      orElse: () => _buckets.first);
  String? _budgetError;

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(authSessionProvider);

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(_existing == null ? tr('Nuevo rubro') : tr('Editar rubro'),
            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
        const SizedBox(height: 16),
        // Los movimientos ya anotados dependen del tipo, así que no cambia después.
        if (_existing == null) SegmentedButton<int>(
          direction: segmentDirection(context),
          segments: [
            ButtonSegment(
                value: 2, label: Text(tr('Gasto')), icon: const Icon(Icons.trending_down)),
            ButtonSegment(
                value: 1, label: Text(tr('Ingreso')), icon: const Icon(Icons.trending_up)),
          ],
          selected: {_selectedType},
          onSelectionChanged: (s) => setState(() => _selectedType = s.first),
        ),
        const SizedBox(height: 14),
        TextField(
          controller: _nameCtrl,
          decoration: InputDecoration(
            labelText: _selectedType == 2
                ? tr('Nombre del Rubro de Gasto')
                : tr('Nombre del Rubro de Ingreso'),
          ),
        ),
        if (_selectedType == 2) ...[
          const SizedBox(height: 14),
          TextField(
            controller: _budgetCtrl,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
              labelText: tr('Presupuesto Mensual Tope (USD)'),
              helperText: tr('Escribe 0 para no poner tope.'),
              errorText: _budgetError,
              prefixIcon: const Icon(Icons.attach_money),
            ),
          ),
          const SizedBox(height: 14),
          DropdownButtonFormField<String>(
            value: _selectedBucket,
            isExpanded: true,
            decoration:
                InputDecoration(labelText: tr('Clasificación Regla 50/30/20')),
            items: _buckets.map((b) => DropdownMenuItem(value: b, child: Text(trFilled(b)))).toList(),
            onChanged: (v) => setState(() => _selectedBucket = v!),
          ),
        ],
        const SizedBox(height: 22),
        FormButtons(
          save: SaveButton(
            label: tr('Guardar Rubro'),
            onPressed: () async {
              final name = corrected(_existing?.name, _nameCtrl.text.trim());
              if (name.isEmpty || user == null) return;
              final budget =
                  _selectedType == 2 ? parseAmount(_budgetCtrl.text) : 0.0;
              if (budget == null || budget < 0) {
                setState(() => _budgetError = tr('Escribe un monto válido.'));
                return;
              }
              final category = CategoryModel(
                id: _existing?.id ?? newLocalId(),
                name: name,
                type: _selectedType,
                monthlyBudget: budget,
                bucket503020: _selectedBucket,
              );
              final actions = ref.read(householdActionsProvider);
              final saved = await runAction(
                context,
                () => _existing != null
                    ? actions.updateCategory(_existing, category)
                    : actions.addCategory(category),
              );
              if (saved && context.mounted) Navigator.pop(context);
            },
          ),
        ),
      ],
    );
  }
}

String _frequencyName(int everyMonths) => switch (everyMonths) {
      1 => tr('Cada mes'),
      12 => tr('Una vez al año'),
      _ => tr('Cada {} meses', [everyMonths]),
    };

String _billDetails(RecurringBillModel b, DateTime now) {
  final amount = currency.format(b.amount);
  final verb = b.isIncome ? tr('Llega') : tr('Vence');
  if (b.everyMonths == 1) return tr('{} el día {} • {}', [verb, b.dueDay, amount]);
  final next = nextDueDate(b, now);
  return [
    tr('{} el {} de {}', [verb, next.day, monthName(next)]),
    amount,
    _frequencyName(b.everyMonths).toLowerCase(),
    if (!b.isIncome)
      tr('aparta {} al mes', [currency.format(b.amount / b.everyMonths)]),
  ].join(' • ');
}
