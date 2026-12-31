import 'dart:convert';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import 'api_client.dart';
import 'bank_statement.dart';
import 'household_actions.dart';
import 'language.dart';
import 'models.dart';
import 'money.dart';
import 'offline.dart';
import 'providers.dart';

/// Trae a una cuenta los movimientos del estado de cuenta del banco. La persona revisa antes de guardar.
class BankImportForm extends ConsumerStatefulWidget {
  const BankImportForm({super.key});
  @override
  ConsumerState<BankImportForm> createState() => _BankImportFormState();
}

class _BankImportFormState extends ConsumerState<BankImportForm> {
  static const _maxRows = 500;

  final _textCtrl = TextEditingController();
  final _balanceCtrl = TextEditingController();
  String? _account;
  String? _error;
  bool _busy = false; // Mientras revisa o guarda, nada se puede cambiar
  BankStatement? _statement;
  Set<int> _recorded = {};
  Set<int> _chosen = {};
  List<String?> _categories = [];
  Map<int, ({RecurringBillModel bill, bool isSure})> _bills = {};
  Set<int> _paysBill = {};

  @override
  void dispose() {
    _textCtrl.dispose();
    _balanceCtrl.dispose();
    super.dispose();
  }

  Future<void> _openFile() async {
    const files = XTypeGroup(
      label: 'CSV',
      extensions: ['csv', 'txt'],
      mimeTypes: ['text/csv', 'text/comma-separated-values', 'text/plain'],
      uniformTypeIdentifiers: ['public.comma-separated-values-text', 'public.plain-text'],
    );
    final file = await openFile(acceptedTypeGroups: const [files]);
    if (file == null) return;
    final bytes = await file.readAsBytes();
    // Un .xls o .xlsx renombrado, o elegido de todos modos.
    if (bytes.length > 1 &&
        (bytes[0] == 0x50 && bytes[1] == 0x4b ||
            bytes[0] == 0xd0 && bytes[1] == 0xcf)) {
      setState(() => _error =
          tr('Es un archivo de Excel. Ábrelo, copia las filas con sus títulos y pégalas aquí, o guárdalo como CSV.'));
      return;
    }
    String text;
    try {
      text = utf8.decode(bytes);
    } on FormatException {
      text = latin1.decode(bytes);
    }
    await _whileBusy(() => _review(text));
  }

  Future<void> _whileBusy(Future<void> Function() action) async {
    if (_busy || !mounted) return;
    setState(() => _busy = true);
    try {
      await action();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _review(String text) async {
    final account = _account;
    if (account == null) return;
    BankStatement? statement;
    try {
      statement = BankStatement.parse(text);
    } on FormatException catch (e) {
      setState(() => _error = e.message);
      return;
    }
    final rows = statement.rows;
    if (rows.length > _maxRows) {
      setState(() => _error =
          tr('Hay {} movimientos. Trae hasta {} a la vez, por ejemplo mes por mes.', [rows.length, _maxRows]));
      return;
    }
    final dates = rows.map((r) => r.date).toList()..sort();
    List<TxItem>? existing;
    final loaded = await runAction(context, () async {
      if (dates.last.difference(dates.first).inDays > 731) {
        throw CashActionException(
            tr('El archivo abarca más de dos años. Trae un periodo más corto.'));
      }
      existing = await ref.read(householdActionsProvider).movementsBetween(
          dates.first.subtract(const Duration(days: 3)),
          dates.last.add(const Duration(days: 3)));
    });
    if (!loaded || !mounted) return;
    // Las categorías se aprenden también de los movimientos más recientes.
    final known = [...existing!, ...ref.read(transactionsListProvider)];
    final categories = ref.read(categoriesProvider);
    setState(() {
      _error = null;
      _statement = statement;
      _recorded = alreadyRecorded(rows, existing!, account);
      _categories = [for (final r in rows) categoryFor(r, known, categories)];
      _bills = billsFor(rows, _recorded, ref.read(recurringBillsProvider),
          ref.read(clockProvider)());
      _paysBill = {
        for (final MapEntry(:key, :value) in _bills.entries)
          if (value.isSure) key
      };
      _chosen = {
        for (var i = 0; i < rows.length; i++)
          if (!_recorded.contains(i)) i
      };
      // El saldo de un estado de cuenta viejo ya no es el de hoy.
      final last = dates.last;
      final isCurrent = ref.read(clockProvider)().difference(last).inDays <= 3 &&
          !known.any((t) =>
              (t.accountName == account ||
                  t.destinationAccountName == account) &&
              t.date.isAfter(DateTime(last.year, last.month, last.day + 1)));
      _balanceCtrl.text =
          isCurrent ? statement!.balance?.toStringAsFixed(2) ?? '' : '';
    });
  }

  Future<void> _save() async {
    final user = ref.read(authSessionProvider);
    final account = _account;
    if (user == null || account == null) return;
    final balanceText = _balanceCtrl.text.trim();
    final balance = balanceText.isEmpty ? null : parseAmount(balanceText);
    if (balanceText.isNotEmpty && balance == null) {
      setState(() => _error = tr('Escribe un saldo válido o déjalo vacío.'));
      return;
    }
    final rows = _statement!.rows;
    final movements = [
      for (final i in _chosen.toList()..sort())
        TxItem(
          id: newMovementId(),
          description: rows[i].description,
          amount: rows[i].amount.abs(),
          type: rows[i].amount > 0 ? 1 : 2,
          categoryName: _categories[i]!,
          accountName: account,
          memberName: user.fullName,
          date: rows[i].date,
          billId: _paysBill.contains(i) ? _bills[i]!.bill.id : null,
        )
    ];
    String? notice;
    final saved = await runAction(
        context,
        () async => notice = await ref
            .read(householdActionsProvider)
            .importMovements(account, movements, balance));
    if (!saved || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    Navigator.pop(context);
    messenger.showSnackBar(SnackBar(
        duration: Duration(seconds: notice == null ? 4 : 10),
        content: Text(notice ??
            (movements.isEmpty
                ? tr('Saldo actualizado.')
                : tr('Movimientos guardados: {}.', [movements.length])))));
  }

  @override
  Widget build(BuildContext context) {
    final accounts = ref.watch(moneyAccountsProvider);
    _account ??= (accounts.where((a) => a.type == 'Banco').firstOrNull ??
            accounts.firstOrNull)
        ?.name;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
            _statement == null
                ? tr('Traer movimientos del banco')
                : tr('Revisa antes de guardar'),
            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
        const SizedBox(height: 14),
        AbsorbPointer(
          absorbing: _busy,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children:
                _statement == null ? _start(accounts) : _preview(_statement!),
          ),
        ),
        if (_error != null) ...[
          const SizedBox(height: 12),
          Text(_error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error)),
        ],
      ],
    );
  }

  List<Widget> _start(List<AccountModel> accounts) => [
        Text(
            tr('Descarga tus movimientos en la página de tu banco. Elige el archivo CSV, o copia las filas de Excel con sus títulos y pégalas abajo.'),
            style: const TextStyle(fontSize: 13)),
        const SizedBox(height: 14),
        DropdownButtonFormField<String>(
          initialValue: _account,
          isExpanded: true,
          decoration: InputDecoration(labelText: tr('Cuenta')),
          items: [
            for (final a in accounts)
              DropdownMenuItem(value: a.name, child: Text(trFilled(a.name)))
          ],
          onChanged: _busy ? null : (v) => setState(() => _account = v),
        ),
        const SizedBox(height: 14),
        SaveButton(onPressed: _openFile, label: tr('Elegir archivo CSV')),
        const SizedBox(height: 14),
        TextField(
          controller: _textCtrl,
          minLines: 3,
          maxLines: 6,
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(
              labelText: tr('O pega aquí las filas'), alignLabelWithHint: true),
        ),
        if (_textCtrl.text.trim().isNotEmpty) ...[
          const SizedBox(height: 14),
          SaveButton(
              onPressed: () => _whileBusy(() => _review(_textCtrl.text)), label: tr('Revisar')),
        ],
      ];

  List<Widget> _preview(BankStatement statement) {
    final rows = statement.rows;
    final all = ref.watch(categoriesProvider);
    final names = {
      for (final type in [1, 2])
        type: [for (final c in all) if (c.type == type) c.name]
    };
    final missing =
        _chosen.any((i) => !names[rows[i].amount > 0 ? 1 : 2]!.contains(_categories[i]));
    return [
      Text(
        [
          tr('{} en el archivo', [rows.length]),
          if (_recorded.isNotEmpty) tr('{} parecen ya anotados', [_recorded.length]),
          if (statement.skipped > 0)
            tr('{} filas no se pudieron leer', [statement.skipped]),
        ].join(' • '),
        style: const TextStyle(fontSize: 13),
      ),
      const SizedBox(height: 8),
      SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.42,
        child: ListView.builder(
          itemCount: rows.length,
          itemBuilder: (context, i) {
            final row = rows[i];
            final options = names[row.amount > 0 ? 1 : 2]!;
            final chosen = _chosen.contains(i);
            return Column(
              children: [
                CheckboxListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  value: chosen,
                  onChanged: (v) => setState(
                      () => v! ? _chosen.add(i) : _chosen.remove(i)),
                  title: Text(row.description,
                      maxLines: 1, overflow: TextOverflow.ellipsis),
                  subtitle: Text(
                      '${DateFormat('dd/MM/yyyy').format(row.date)}${_recorded.contains(i) ? tr(' • Parece ya anotado') : ''}'),
                  secondary: Text(
                      '${row.amount > 0 ? '+' : '-'}${currency.format(row.amount.abs())}',
                      style: const TextStyle(fontWeight: FontWeight.bold)),
                ),
                if (chosen)
                  Padding(
                    padding: const EdgeInsets.only(left: 48, bottom: 6),
                    child: DropdownButton<String>(
                      isExpanded: true,
                      isDense: true,
                      value: options.contains(_categories[i])
                          ? _categories[i]
                          : null,
                      hint: Text(tr('Elige la categoría')),
                      style: TextStyle(
                          fontSize: 13,
                          color: Theme.of(context).colorScheme.onSurface),
                      items: [
                        for (final name in options)
                          DropdownMenuItem(
                              value: name,
                              child: Text(trFilled(name),
                                  overflow: TextOverflow.ellipsis))
                      ],
                      onChanged: (v) => setState(() => _categories[i] = v),
                    ),
                  ),
                if (_bills[i]?.bill case final bill? when chosen)
                  Padding(
                    padding: const EdgeInsets.only(left: 48, bottom: 8),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: FilterChip(
                        label: Text(bill.isIncome
                            ? tr('Es tu ingreso fijo: {}', [bill.title])
                            : tr('Es tu pago fijo: {}', [bill.title])),
                        selected: _paysBill.contains(i),
                        onSelected: (v) => setState(() =>
                            v ? _paysBill.add(i) : _paysBill.remove(i)),
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
      ),
      const SizedBox(height: 12),
      TextField(
        controller: _balanceCtrl,
        onChanged: (_) => setState(() {}),
        keyboardType: const TextInputType.numberWithOptions(
            decimal: true, signed: true),
        decoration: InputDecoration(
          labelText: tr('Saldo de hoy según el banco (USD)'),
          helperText:
              tr('La cuenta queda con este saldo. Si lo dejas vacío, se suman y restan los movimientos.'),
          helperMaxLines: 2,
          prefixIcon: const Icon(Icons.attach_money),
        ),
      ),
      const SizedBox(height: 16),
      Row(
        children: [
          Expanded(
            child: OutlinedButton(
              style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 14)),
              onPressed: () => setState(() {
                _statement = null;
                _error = null;
              }),
              child: Text(tr('Volver')),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            flex: 2,
            child: missing || (_chosen.isEmpty && _balanceCtrl.text.isEmpty)
                ? FilledButton(
                    style: FilledButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 14)),
                    onPressed: null,
                    child: Text(tr('Guardar')))
                : SaveButton(
                    onPressed: () => _whileBusy(_save),
                    label: _chosen.isEmpty
                        ? tr('Actualizar saldo')
                        : tr('Guardar {}', [_chosen.length])),
          ),
        ],
      ),
    ];
  }
}
