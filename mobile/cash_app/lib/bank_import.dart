import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import 'api_client.dart';
import 'bank_statement.dart';
import 'household_actions.dart';
import 'language.dart';
import 'loans.dart';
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
  static const _transfer = '\u0000'; // Va antes de una cuenta, para no confundirla con una categoría

  final _textCtrl = TextEditingController();
  final _balanceCtrl = TextEditingController();
  String? _account;
  String? _error;
  bool _busy = false; // Mientras revisa o guarda, nada se puede cambiar
  BankStatement? _statement;
  List<TxItem> _existing = []; // Lo anotado en las fechas del archivo
  Set<int> _recorded = {};
  Set<int> _chosen = {};
  List<String?> _categories = [];
  Map<int, String> _others = {}; // De una transferencia, la otra cuenta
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
      label: 'Excel, CSV',
      extensions: ['xlsx', 'xls', 'csv', 'txt'],
      mimeTypes: [
        'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
        'application/vnd.ms-excel',
        'text/csv',
        'text/comma-separated-values',
        'text/plain',
        // Lo que Android anota cuando la página del banco no dice qué es.
        'application/octet-stream',
      ],
      uniformTypeIdentifiers: [
        'org.openxmlformats.spreadsheetml.sheet',
        'com.microsoft.excel.xls',
        'public.comma-separated-values-text',
        'public.plain-text',
      ],
    );
    final file = await openFile(acceptedTypeGroups: const [files]);
    if (file == null) return;
    final bytes = await file.readAsBytes();
    await _whileBusy(() => _review(() => BankStatement.read(bytes)));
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

  Future<void> _review(BankStatement Function() read) async {
    if (_account == null) return;
    final BankStatement statement;
    try {
      statement = read();
    } on FormatException catch (e) {
      setState(() => _error = e.message);
      return;
    }
    var found = statement;
    if (_isCard && found.canSwap && !found.isUnclear) {
      // En una tarjeta hay más compras que pagos. Muchos archivos traen las compras en positivo.
      final positive = found.rows.where((r) => r.amount > 0).length;
      if (positive * 2 > found.rows.length) found = found.swapped;
    }
    final rows = found.rows;
    if (rows.length > _maxRows) {
      setState(() => _error =
          tr('Hay {} movimientos. Trae hasta {} a la vez, por ejemplo mes por mes.', [rows.length, _maxRows]));
      return;
    }
    final dates = rows.map((r) => r.date).toList()..sort();
    final loaded = await runAction(context, () async {
      if (dates.last.difference(dates.first).inDays > 731) {
        throw CashActionException(
            tr('El archivo abarca más de dos años. Trae un periodo más corto.'));
      }
      _existing = await ref.read(householdActionsProvider).movementsBetween(
          dates.first.subtract(const Duration(days: 3)),
          dates.last.add(const Duration(days: 3)));
    });
    if (loaded && mounted) _show(found);
  }

  bool get _isCard => ref
      .read(moneyAccountsProvider)
      .any((a) => a.name == _account && a.isCard);

  /// De donde pudo venir el dinero, o a donde pudo pasar. Con una persona es un préstamo.
  List<AccountModel> get _otherAccounts => [
        for (final a in ref.read(accountsProvider))
          if (a.name != _account && (!a.isLoan || a.balance != 0)) a
      ];

  // Las categorías se aprenden también de los movimientos más recientes.
  List<TxItem> get _known =>
      [..._existing, ...ref.read(transactionsListProvider)];

  void _show(BankStatement statement) {
    final rows = statement.rows;
    final account = _account!;
    final known = _known;
    final categories = ref.read(categoriesProvider);
    setState(() {
      _error = null;
      _statement = statement;
      _categories = [for (final r in rows) categoryFor(r, known, categories)];
      _others = {
        for (final (i, row) in rows.indexed)
          if (_otherFor(row, known) case final other?) i: other
      };
      _recorded = {};
      _chosen = {for (var i = 0; i < rows.length; i++) i};
      _bills = {};
      _paysBill = {};
      _match();
      // El saldo de un estado de cuenta viejo ya no es el de hoy.
      final last = rows.map((r) => r.date).reduce((a, b) => a.isAfter(b) ? a : b);
      final isCurrent = ref.read(clockProvider)().difference(last).inDays <= 3 &&
          !known.any((t) =>
              (t.accountName == account ||
                  t.destinationAccountName == account) &&
              t.date.isAfter(DateTime(last.year, last.month, last.day + 1)));
      _balanceCtrl.text =
          isCurrent ? (_isCard ? statement.balance?.abs() : statement.balance)?.toStringAsFixed(2) ?? '' : '';
    });
  }

  /// Busca lo que ya está anotado y los pagos fijos. Lo que la persona marcó sigue igual, salvo donde esto cambió.
  void _match() {
    final rows = _statement!.rows;
    final recorded = alreadyRecorded(rows, _existing, _account!);
    final bills = billsFor(rows, recorded, ref.read(recurringBillsProvider),
        ref.read(clockProvider)());
    for (var i = 0; i < rows.length; i++) {
      if (recorded.contains(i) != _recorded.contains(i)) {
        recorded.contains(i) ? _chosen.remove(i) : _chosen.add(i);
      }
      if (bills[i]?.bill.id != _bills[i]?.bill.id) {
        bills[i]?.isSure ?? false ? _paysBill.add(i) : _paysBill.remove(i);
      }
    }
    _recorded = recorded;
    _bills = bills;
  }

  String? _otherFor(StatementRow row, List<TxItem> known) {
    final others = [
      for (final a in ref.read(moneyAccountsProvider))
        if (a.isCard != _isCard) a.name
    ];
    final name = otherAccountFor(row, known, _account!,
        cardPayer: _isCard ? others.firstOrNull : null,
        cards: _isCard ? const [] : others);
    return _otherAccounts.any((a) => a.name == name) ? name : null;
  }

  /// Elige la categoría o la otra cuenta de la fila [i], y de las siguientes que se llaman igual y tenían lo mismo.
  void _choose(int i, String value) => setState(() {
        final rows = _statement!.rows;
        final before = (_categories[i], _others[i]);
        for (var j = i; j < rows.length; j++) {
          if (j > i &&
              ((_categories[j], _others[j]) != before ||
                  rows[j].amount > 0 != rows[i].amount > 0 ||
                  !isSameText(rows[j].description, rows[i].description))) {
            continue;
          }
          if (value.startsWith(_transfer)) {
            _others[j] = value.substring(_transfer.length);
          } else {
            _others.remove(j);
            _categories[j] = value;
          }
        }
      });

  /// La fila [i] pasa de gasto a ingreso, o al revés.
  void _swapRow(int i) => setState(() {
        final row = _statement!.rows[i] = _statement!.rows[i].swapped;
        final known = _known;
        _categories[i] = categoryFor(row, known, ref.read(categoriesProvider));
        _others.remove(i);
        if (_otherFor(row, known) case final other?) _others[i] = other;
        _match();
      });

  Future<void> _save() async {
    final user = ref.read(authSessionProvider);
    final account = _account;
    if (user == null || account == null) return;
    final balanceText = _balanceCtrl.text.trim();
    var balance = balanceText.isEmpty ? null : parseAmount(balanceText);
    if (balance != null && _isCard) balance = 0 - balance;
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
          type: _others.containsKey(i) ? 3 : rows[i].amount > 0 ? 1 : 2,
          categoryName:
              _others.containsKey(i) ? 'Transferencia' : _categories[i]!,
          accountName:
              rows[i].amount > 0 ? _others[i] ?? account : account,
          destinationAccountName: !_others.containsKey(i)
              ? null
              : rows[i].amount > 0
                  ? account
                  : _others[i],
          memberName: user.fullName,
          date: rows[i].date,
          billId: _paysBill.contains(i) && !_others.containsKey(i)
              ? _bills[i]!.bill.id
              : null,
        )
    ];
    String? notice;
    final actions = ref.read(householdActionsProvider);
    final accounts = ref.read(moneyAccountsProvider);
    final saved = await runAction(context, () async {
      await moveCardDates(actions, accounts, movements);
      notice = await actions.importMovements(account, movements, balance);
    });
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
            tr('Descarga tus movimientos en la página de tu banco, en Excel, CSV o texto, y elige aquí el archivo. También puedes copiar las filas con sus títulos y pegarlas abajo.'),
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
        SaveButton(onPressed: _openFile, label: tr('Elegir el archivo')),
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
              onPressed: () => _whileBusy(
                  () => _review(() => BankStatement.parse(_textCtrl.text))),
              label: tr('Revisar')),
        ],
      ];

  List<Widget> _preview(BankStatement statement) {
    final rows = statement.rows;
    final all = ref.watch(categoriesProvider);
    final names = {
      for (final type in [1, 2])
        type: [for (final c in all) if (c.type == type) c.name]
    };
    final missing = _chosen.any((i) =>
        !_others.containsKey(i) &&
        !names[rows[i].amount > 0 ? 1 : 2]!.contains(_categories[i]));
    final accounts = _otherAccounts;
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
      if (statement.isUnclear)
        Text(
            tr('El archivo no dice qué es gasto y qué es ingreso. Lo que no está claro quedó como gasto.'),
            style: const TextStyle(fontSize: 13)),
      if (statement.canSwap)
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: () => _show(statement.swapped),
            icon: const Icon(Icons.swap_vert, size: 18),
            label: Text(tr('Cambiar gastos por ingresos')),
          ),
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
                      value: _others.containsKey(i)
                          ? '$_transfer${_others[i]}'
                          : options.contains(_categories[i])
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
                                  overflow: TextOverflow.ellipsis)),
                        for (final a in accounts)
                          DropdownMenuItem(
                              value: '$_transfer${a.name}',
                              child: Text(
                                  row.amount > 0
                                      ? tr('Vino de {}', [trFilled(a.name)])
                                      : tr('Pasó a {}', [trFilled(a.name)]),
                                  overflow: TextOverflow.ellipsis)),
                        DropdownMenuItem(
                            value: '',
                            child: Text(row.amount > 0
                                ? tr('No es un ingreso, es un gasto')
                                : tr('No es un gasto, es un ingreso'))),
                      ],
                      onChanged: (v) => v == '' ? _swapRow(i) : _choose(i, v!),
                    ),
                  ),
                if (_bills[i]?.bill case final bill?
                    when chosen && !_others.containsKey(i))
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
          labelText: _isCard
              ? tr('Lo que debes hoy según el banco (USD)')
              : tr('Saldo de hoy según el banco (USD)'),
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
