
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import 'bank_import.dart';
import 'common_widgets.dart';
import 'household_actions.dart';
import 'loans.dart';
import 'models.dart';
import 'money.dart';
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
    final currency = NumberFormat.currency(symbol: '\$', decimalDigits: 2);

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
            const Text('1. Cuentas y Billeteras Digitales',
                style: TextStyle(fontSize: 19, fontWeight: FontWeight.bold)),
            Wrap(
              spacing: 8,
              children: [
                FilledButton.tonalIcon(
                  onPressed: () => _openAccountForm(context,
                      defaultType: 'Billetera Digital'),
                  icon: const Icon(Icons.qr_code_2, size: 18),
                  label: const Text('+ Billetera Digital'),
                ),
                FilledButton.icon(
                  onPressed: () =>
                      _openAccountForm(context, defaultType: 'Banco'),
                  icon: const Icon(Icons.add, size: 18),
                  label: const Text('+ Cuenta'),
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
            child: ListTile(
              leading: CircleAvatar(
                backgroundColor: isDigital ? context.scheme.primary : null,
                foregroundColor: isDigital ? context.scheme.onPrimary : null,
                child: Icon(getAccountTypeIcon(a.type), size: 20),
              ),
              title: Text(a.name,
                  style: const TextStyle(fontWeight: FontWeight.bold)),
              subtitle:
                  Text('Tipo: ${a.type} • Saldo: ${currency.format(a.balance)}'),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    tooltip: 'Editar cuenta',
                    icon: Icon(Icons.edit_outlined, color: context.scheme.primary),
                    onPressed: () => _openAccountForm(context,
                        defaultType: a.type, existing: a),
                  ),
                  IconButton(
                    tooltip: 'Eliminar cuenta',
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
            label: const Text('Traer movimientos del banco'),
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
            const Text('3. Pagos e Ingresos Fijos',
                style: TextStyle(fontSize: 19, fontWeight: FontWeight.bold)),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                FilledButton.tonalIcon(
                  onPressed: () => _openAddRecurringBillModal(context),
                  icon: const Icon(Icons.add_alarm, size: 18),
                  label: const Text('+ Nuevo Pago Fijo'),
                ),
                FilledButton.tonalIcon(
                  onPressed: () => showAdaptiveSheetOrDialog(
                      context: context,
                      child: const _AddRecurringBillForm(isIncome: true)),
                  icon: const Icon(Icons.event_repeat, size: 18),
                  label: const Text('+ Ingreso Fijo'),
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
                'No tienes pagos fijos configurados. Agrega internet, luz, arriendo o colegiaturas con "+ Nuevo Pago Fijo", y tu sueldo con "+ Ingreso Fijo".',
                style: TextStyle(fontSize: 12, color: context.scheme.onSurfaceVariant),
              ),
            ),
          ),
        ...bills.map((b) => Card(
              margin: const EdgeInsets.only(bottom: 8),
              child: ListTile(
                leading: Icon(b.isPaidIn(now) ? Icons.check_circle : b.isDueIn(now) ? Icons.schedule : Icons.event_outlined,
                    color: b.isPaidIn(now) ? context.cashColors.done : b.isDueIn(now) ? context.cashColors.waiting : null),
                title: Text(b.title,
                    style: const TextStyle(fontWeight: FontWeight.bold)),
                subtitle: Text(_billDetails(b, now, currency)),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (b.isPaidIn(now))
                      Chip(label: Text(b.isIncome ? 'Recibido' : 'Pagado'))
                    else if (b.isDueIn(now))
                      FilledButton.tonal(
                        onPressed: () => openBillPayment(context, ref, b),
                        child: Text(b.isIncome ? 'Recibir' : 'Pagar'),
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
            const Text('4. Tipos de Gastos y Presupuestos Mensuales',
                style: TextStyle(fontSize: 19, fontWeight: FontWeight.bold)),
            FilledButton.tonalIcon(
              onPressed: () => _openAddCategoryModal(context, defaultType: 2),
              icon: const Icon(Icons.add, size: 18),
              label: const Text('+ Rubro de Gasto'),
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
            child: ListTile(
              title: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                      child: Text(c.name,
                          style:
                              const TextStyle(fontWeight: FontWeight.bold))),
                  Text(
                      c.monthlyBudget > 0
                          ? '${currency.format(spent)} / ${currency.format(c.monthlyBudget)}'
                          : '${currency.format(spent)}, sin tope',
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
                  Text(c.bucket503020, style: const TextStyle(fontSize: 11)),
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
            const Text('5. Tipos de Ingresos',
                style: TextStyle(fontSize: 19, fontWeight: FontWeight.bold)),
            FilledButton.tonalIcon(
              onPressed: () => _openAddCategoryModal(context, defaultType: 1),
              icon: const Icon(Icons.add, size: 18),
              label: const Text('+ Rubro de Ingreso'),
            ),
          ],
        ),
        const SizedBox(height: 10),
        ...incomeCats.map((c) => Card(
              margin: const EdgeInsets.only(bottom: 8),
              child: ListTile(
                leading: CircleAvatar(
                  backgroundColor: context.cashColors.income.withOpacity(0.12),
                  child: Icon(Icons.trending_up,
                      color: context.cashColors.income, size: 18),
                ),
                title: Text(c.name,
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
  late final String _initialBalance;
  String? _balanceError;

  @override
  void initState() {
    super.initState();
    _selectedType = widget.existing?.type ?? widget.defaultType;
    _nameCtrl = TextEditingController(text: widget.existing?.name ?? '');
    _balanceCtrl = TextEditingController(
        text: widget.existing != null
            ? widget.existing!.balance.toStringAsFixed(2)
            : '0.00');
    _initialBalance = _balanceCtrl.text;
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
              ? 'Editar Cuenta / Billetera'
              : 'Nueva Cuenta o Billetera Digital',
          style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 16),
        DropdownButtonFormField<String>(
          value: _selectedType,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Opción de Saldo / Tipo'),
          items: [
            'Billetera Digital',
            'Banco',
            'Efectivo',
            'Tarjeta de Crédito',
            'Ahorro',
            'Cooperativa'
          ].map((t) => DropdownMenuItem(value: t, child: Text(t))).toList(),
          onChanged: (v) => setState(() => _selectedType = v!),
        ),
        const SizedBox(height: 14),
        TextField(
          controller: _nameCtrl,
          decoration: InputDecoration(
            labelText: isDigital
                ? 'Nombre de la Billetera Digital'
                : 'Nombre de la Cuenta',
            hintText: isDigital
                ? 'Ej. Payphone, Deuna, Peigo...'
                : 'Ej. Banco Pichincha, Produbanco...',
          ),
        ),
        const SizedBox(height: 14),
        TextField(
          controller: _balanceCtrl,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(
            errorText: _balanceError,
            labelText: 'Saldo Disponible Actual (USD)',
            prefixIcon: const Icon(Icons.attach_money),
          ),
        ),
        const SizedBox(height: 22),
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
                label: 'Guardar',
                onPressed: () async {
                  final name = _nameCtrl.text.trim();
                  final balance = parseAmount(_balanceCtrl.text);
                  if (name.isEmpty || user == null) return;
                  if (balance == null) {
                    setState(() => _balanceError = 'Escribe un saldo válido.');
                    return;
                  }
                  final existing = widget.existing;
                  final actions = ref.read(householdActionsProvider);
                  final saved = await runAction(
                    context,
                    () => existing == null
                        ? actions.addAccount(name, _selectedType, balance)
                        : actions.updateAccount(
                            existing,
                            name,
                            _selectedType,
                            _balanceCtrl.text == _initialBalance
                                ? null
                                : balance),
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
                    ? 'Nuevo ingreso fijo'
                    : 'Nuevo pago fijo')
                : (_isIncome ? 'Editar ingreso fijo' : 'Editar pago fijo'),
            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
        const SizedBox(height: 14),
        TextField(
          controller: _titleCtrl,
          decoration: InputDecoration(
            labelText: _isIncome
                ? 'Concepto (Ej. Sueldo o pensión)'
                : 'Concepto (Ej. Internet, Arriendo, Seguro)',
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _amountCtrl,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: const InputDecoration(
            labelText: 'Monto de cada pago (USD)',
            prefixIcon: Icon(Icons.attach_money),
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _dueDayCtrl,
          keyboardType: TextInputType.number,
          decoration: InputDecoration(
            labelText: _isIncome
                ? 'Día del mes en que llega (1 al 31)'
                : 'Día de vencimiento del mes (1 al 31)',
            prefixIcon: const Icon(Icons.calendar_today),
          ),
        ),
        const SizedBox(height: 12),
        DropdownButtonFormField<int>(
          initialValue: _everyMonths,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Se repite'),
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
                    ? 'Mes'
                    : 'Uno de los meses en que toca'),
            items: [
              for (var m = 1; m <= 12; m++)
                DropdownMenuItem(value: m, child: Text(monthNames[m - 1]))
            ],
            onChanged: (v) => setState(() => _dueMonth = v!),
          ),
        ],
        const SizedBox(height: 12),
        DropdownButtonFormField<String>(
          initialValue: _category,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Categoría'),
          items: categories
              .map((c) => DropdownMenuItem(
                    value: c.name,
                    child: Text(c.name, overflow: TextOverflow.ellipsis),
                  ))
              .toList(),
          onChanged: (v) => setState(() => _category = v),
        ),
        const SizedBox(height: 22),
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
                label: _isIncome ? 'Guardar ingreso fijo' : 'Guardar Pago Fijo',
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
  late final _nameCtrl = TextEditingController(text: _existing?.name);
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
        Text(_existing == null ? 'Nuevo rubro' : 'Editar rubro',
            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
        const SizedBox(height: 16),
        // Los movimientos ya anotados dependen del tipo, así que no cambia después.
        if (_existing == null) SegmentedButton<int>(
          segments: const [
            ButtonSegment(
                value: 2, label: Text('Gasto'), icon: Icon(Icons.trending_down)),
            ButtonSegment(
                value: 1, label: Text('Ingreso'), icon: Icon(Icons.trending_up)),
          ],
          selected: {_selectedType},
          onSelectionChanged: (s) => setState(() => _selectedType = s.first),
        ),
        const SizedBox(height: 14),
        TextField(
          controller: _nameCtrl,
          decoration: InputDecoration(
            labelText: _selectedType == 2
                ? 'Nombre del Rubro de Gasto'
                : 'Nombre del Rubro de Ingreso',
          ),
        ),
        if (_selectedType == 2) ...[
          const SizedBox(height: 14),
          TextField(
            controller: _budgetCtrl,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
              labelText: 'Presupuesto Mensual Tope (USD)',
              helperText: 'Escribe 0 para no poner tope.',
              errorText: _budgetError,
              prefixIcon: const Icon(Icons.attach_money),
            ),
          ),
          const SizedBox(height: 14),
          DropdownButtonFormField<String>(
            value: _selectedBucket,
            isExpanded: true,
            decoration:
                const InputDecoration(labelText: 'Clasificación Regla 50/30/20'),
            items: _buckets.map((b) => DropdownMenuItem(value: b, child: Text(b))).toList(),
            onChanged: (v) => setState(() => _selectedBucket = v!),
          ),
        ],
        const SizedBox(height: 22),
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
                label: 'Guardar Rubro',
                onPressed: () async {
                  final name = _nameCtrl.text.trim();
                  if (name.isEmpty || user == null) return;
                  final budget =
                      _selectedType == 2 ? parseAmount(_budgetCtrl.text) : 0.0;
                  if (budget == null || budget < 0) {
                    setState(() => _budgetError = 'Escribe un monto válido.');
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
        ),
      ],
    );
  }
}

String _frequencyName(int everyMonths) => switch (everyMonths) {
      1 => 'Cada mes',
      12 => 'Una vez al año',
      _ => 'Cada $everyMonths meses',
    };

String _billDetails(RecurringBillModel b, DateTime now, NumberFormat currency) {
  final amount = currency.format(b.amount);
  final verb = b.isIncome ? 'Llega' : 'Vence';
  if (b.everyMonths == 1) return '$verb el día ${b.dueDay} • $amount';
  final next = nextDueDate(b, now);
  return [
    '$verb el ${next.day} de ${monthName(next)}',
    amount,
    _frequencyName(b.everyMonths).toLowerCase(),
    if (!b.isIncome)
      'aparta ${currency.format(b.amount / b.everyMonths)} al mes',
  ].join(' • ');
}
