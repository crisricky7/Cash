import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import 'account_dialogs.dart';
import 'api_client.dart';
import 'app_name.dart';
import 'common_widgets.dart';
import 'files.dart';
import 'household_actions.dart';
import 'language.dart';
import 'models.dart';
import 'money.dart';
import 'month_report.dart';
import 'movement_form.dart';
import 'movements.dart';
import 'providers.dart';
import 'spreadsheet.dart';
import 'theme.dart';

final _day = DateFormat('dd/MM/yyyy');

void openMovements(BuildContext context,
        [MovementFilter filter = const MovementFilter()]) =>
    Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => MovementsView(filter: filter)));

/// Guarda en un archivo de Excel los movimientos que cumplen [filter]. [button] es el que se tocó.
Future<void> saveMovements(
    BuildContext button, WidgetRef ref, MovementFilter filter) {
  final actions = ref.read(householdActionsProvider);
  final save = ref.read(saveFileProvider);
  final day = DateFormat('yyyy-MM-dd').format(ref.read(clockProvider)());
  return runAction(button, () async {
    final items = await actions.everyMovement(filter);
    if (!button.mounted) return;
    await save(
        button,
        '${appName.toLowerCase()}-movimientos-$day.xlsx',
        writeSpreadsheet(tr('Movimientos'), [
          [
            tr('Fecha'), tr('Tipo'), tr('Categoría'), tr('Descripción'), //
            tr('Cuenta'), tr('Cuenta destino'), tr('Persona'), tr('Monto (USD)')
          ],
          for (final t in items)
            [
              t.date,
              switch (t.type) {
                1 => tr('Ingreso'),
                3 => trFilled('Transferencia'),
                _ => tr('Gasto'),
              },
              t.type == 3 ? '' : trFilled(t.categoryName),
              trFilled(t.description),
              trFilled(t.accountName),
              trFilled(t.destinationAccountName ?? ''),
              t.memberName,
              t.amount,
            ]
        ]),
        'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet');
  });
}

/// Un movimiento de una lista. Se toca para editarlo.
class MovementTile extends ConsumerWidget {
  final TxItem movement;

  /// Después de editarlo o eliminarlo.
  final VoidCallback? onChanged;
  const MovementTile(this.movement, {super.key, this.onChanged});

  Future<void> _edit(BuildContext context) async {
    await showAdaptiveSheetOrDialog(
        context: context, child: ManualTxFormModal(existing: movement));
    onChanged?.call();
  }

  Future<void> _delete(BuildContext context, WidgetRef ref) async {
    final t = movement;
    if (!await confirmAction(context,
            title: tr('Eliminar movimiento'),
            message:
                '${trFilled(t.description)}, ${currency.format(t.amount)}. ${t.type == 3 ? tr('El dinero vuelve a la cuenta de donde salió.') : tr('El saldo de {} queda como si no se hubiera anotado.', [trFilled(t.accountName)])}',
            action: tr('Eliminar')) ||
        !context.mounted) {
      return;
    }
    final messenger = ScaffoldMessenger.of(context);
    final deleted = await runAction(
        context, () => ref.read(householdActionsProvider).deleteMovement(t));
    if (deleted) {
      messenger.showSnackBar(SnackBar(
          content: Text(tr('Movimiento eliminado y saldo actualizado.'))));
    }
    onChanged?.call();
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = movement;
    final colors = context.cashColors;
    final (color, icon, sign) = switch (t.type) {
      1 => (colors.income, Icons.arrow_downward, '+'),
      3 => (colors.transfer, Icons.swap_horiz, '⇄ '),
      _ => (colors.expense, Icons.arrow_upward, '-'),
    };
    final date = DateFormat(
            t.date.year == ref.watch(todayProvider).year ? 'dd/MM' : 'dd/MM/yyyy')
        .format(t.date);
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      clipBehavior: Clip.antiAlias,
      child: ItemTile(
        onTap: () => _edit(context),
        leading: CircleAvatar(
          backgroundColor: color.withValues(alpha: 0.12),
          child: Icon(
              !t.isPending
                  ? icon
                  : t.sendError == null
                      ? Icons.schedule_send_outlined
                      : Icons.error_outline,
              color: color,
              size: 18),
        ),
        title: Text(trFilled(t.description),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontWeight: FontWeight.bold)),
        subtitle: Text(
          t.sendError != null
              ? tr('No se pudo enviar: {}', [trFilled(t.sendError!)])
              : t.isPending
                  ? tr('Por enviar • {}', [trFilled(t.accountName)])
                  : t.type == 3
                      ? '$date • ${trFilled(t.accountName)} → ${trFilled(t.destinationAccountName ?? '')}'
                      : '$date • ${trFilled(t.categoryName)} • ${trFilled(t.accountName)} • ${t.memberName}',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 12),
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('$sign${currency.format(t.amount)}',
                style: TextStyle(
                    fontWeight: FontWeight.bold, fontSize: 14, color: color)),
            IconButton(
              tooltip: tr('Eliminar {}', [trFilled(t.description)]),
              icon: Icon(Icons.delete_outline,
                  size: 18, color: context.scheme.onSurfaceVariant),
              onPressed: () => _delete(context, ref),
            ),
          ],
        ),
      ),
    );
  }
}

/// Todos los movimientos del hogar, con búsqueda y filtros. Trae más al llegar al final.
class MovementsView extends ConsumerStatefulWidget {
  final MovementFilter filter;
  const MovementsView({super.key, this.filter = const MovementFilter()});
  @override
  ConsumerState<MovementsView> createState() => _MovementsViewState();
}

class _MovementsViewState extends ConsumerState<MovementsView> {
  late var _filter = widget.filter;
  late final _textCtrl = TextEditingController(text: _filter.text);
  var _items = <TxItem>[];
  MovementTotals? _totals;
  String? _next, _error;
  bool _isLoading = false, _isOffline = false;
  int _searchNumber = 0;
  Timer? _typing;

  @override
  void initState() {
    super.initState();
    // Los providers no se pueden cambiar mientras se construye la pantalla.
    Future.microtask(_search);
  }

  @override
  void dispose() {
    _typing?.cancel();
    _textCtrl.dispose();
    super.dispose();
  }

  void _use(MovementFilter filter) {
    _filter = filter;
    _search();
  }

  /// Busca desde el principio y trae por lo menos [atLeast], para no perder el lugar al volver a buscar.
  Future<void> _search({int atLeast = 1}) =>
      _load(replace: true, atLeast: atLeast);

  Future<void> _load({required bool replace, int atLeast = 1}) async {
    if (!mounted) return;
    final number = ++_searchNumber;
    setState(() {
      _isLoading = true;
      _error = null;
    });
    final actions = ref.read(householdActionsProvider);
    final found = {if (!replace) for (final t in _items) t.id: t};
    final before = found.length;
    var next = replace ? null : _next;
    var totals = replace ? null : _totals;
    var isOffline = false;
    String? error;
    try {
      do {
        final page = await actions.searchMovements(_filter, after: next);
        // Una respuesta vieja no debe pisar a una búsqueda más nueva.
        if (!mounted || number != _searchNumber) return;
        for (final t in page.items) {
          found.putIfAbsent(t.id, () => t);
        }
        totals ??= page.totals;
        isOffline = page.isOffline;
        next = page.next;
      } while (next != null && found.length - before < atLeast);
    } on CashActionException catch (e) {
      if (!mounted || number != _searchNumber) return;
      error = e.message;
    }
    setState(() {
      _isLoading = false;
      _error = error;
      // Si falló al volver a buscar, se queda lo que ya se veía.
      if (error != null && replace && _items.isNotEmpty) return;
      _items = found.values.toList();
      _next = next;
      _totals = totals;
      _isOffline = isOffline;
    });
  }

  void _reload() => _search(atLeast: _items.length);

  @override
  Widget build(BuildContext context) {
    // Anotó algo otra persona, o cambió un movimiento de esta lista.
    ref.listen(transactionsListProvider, (before, after) {
      if (_signature(before ?? const []) != _signature(after)) _reload();
    });
    final accounts = ref.watch(accountsProvider);
    final categories = ref.watch(categoriesProvider);
    final members = ref.watch(householdMembersProvider);
    final itemCount = _items.length + 2;
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('Movimientos')),
        actions: [
          Builder(
            builder: (button) => IconButton(
              tooltip: tr('Guardar estos movimientos en un archivo de Excel'),
              icon: const Icon(Icons.file_download_outlined),
              onPressed: _items.isEmpty ? null : () => saveMovements(button, ref, _filter),
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: ListView.builder(
              padding: const EdgeInsets.all(16),
              itemCount: itemCount,
              itemBuilder: (context, index) {
                if (index == 0) {
                  return _header(context, accounts, categories, members);
                }
                if (index == itemCount - 1) return _end(context);
                final movement = _items[index - 1];
                return MovementTile(movement,
                    key: ValueKey(movement.id), onChanged: _reload);
              },
            ),
          ),
        ),
      ),
    );
  }

  static String _signature(List<TxItem> items) => [
        for (final t in items)
          '${t.id}|${t.amount}|${t.date}|${t.description}|${t.categoryName}|${t.accountName}|${t.destinationAccountName}|${t.isPending}|${t.sendError}'
      ].join('\n');

  Widget _header(BuildContext context, List<AccountModel> accounts,
      List<CategoryModel> categories, List<HouseholdMember> members) {
    final totals = _totals;
    final options = {
      tr('Este mes'): MovementFilter.month(ref.watch(todayProvider)),
      tr('El mes pasado'): MovementFilter.month(
          DateTime(ref.watch(todayProvider).year, ref.watch(todayProvider).month - 1)),
    };
    final year = ref.watch(todayProvider).year;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextField(
          controller: _textCtrl,
          textInputAction: TextInputAction.search,
          onChanged: (text) {
            _typing?.cancel();
            _typing = Timer(const Duration(milliseconds: 350),
                () => _use(_filter.copyWith(text: text)));
          },
          decoration: InputDecoration(
            labelText: tr('Buscar'),
            helperText: tr('Descripción, categoría, cuenta o monto'),
            helperMaxLines: 2,
            prefixIcon: const Icon(Icons.search),
          ),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            _FilterChip<(DateTime, DateTime)>(
              name: tr('Fechas'),
              value: _daysText,
              chosen: switch ((_filter.from, _filter.to)) {
                (final from?, final to?) => (from, to),
                _ => null
              },
              options: [
                for (final MapEntry(:key, :value) in options.entries)
                  (key, (value.from!, value.to!)),
                (tr('Este año'), (DateTime(year), DateTime(year, 12, 31))),
              ],
              other: (tr('Elegir fechas'), _pickDays),
              onChanged: (days) => _use(_filter.copyWith(days: () => days)),
            ),
            _FilterChip<int>(
              name: tr('Tipo'),
              value: _typeNames[_filter.type],
              chosen: _filter.type,
              options: [
                for (final MapEntry(:key, :value) in _typeNames.entries)
                  (value, key)
              ],
              onChanged: (type) => _use(_filter.copyWith(type: () => type)),
            ),
            _FilterChip<String>(
              name: tr('Categoría'),
              value: _shown(_filter.category),
              chosen: _filter.category,
              options: [for (final c in categories) (trFilled(c.name), c.name)],
              onChanged: (name) =>
                  _use(_filter.copyWith(category: () => name)),
            ),
            _FilterChip<String>(
              name: tr('Cuenta'),
              value: _shown(_filter.account),
              chosen: _filter.account,
              options: [for (final a in accounts) (trFilled(a.name), a.name)],
              onChanged: (name) => _use(_filter.copyWith(account: () => name)),
            ),
            if (members.length > 1 || _filter.member != null)
              _FilterChip<String>(
                name: tr('Persona'),
                value: _filter.member,
                chosen: _filter.member,
                options: [for (final m in members) (m.name, m.name)],
                onChanged: (name) =>
                    _use(_filter.copyWith(member: () => name)),
              ),
          ],
        ),
        const SizedBox(height: 10),
        if (totals != null)
          Semantics(
            liveRegion: true,
            child: Wrap(
              spacing: 14,
              runSpacing: 2,
              children: [
                Text(
                    totals.count == 1
                        ? tr('1 movimiento')
                        : tr('{} movimientos', [totals.count]),
                    style: const TextStyle(fontWeight: FontWeight.bold)),
                if (totals.income > 0)
                  Text(tr('Ingresos: {}', [currency.format(totals.income)]),
                      style: TextStyle(color: context.cashColors.income)),
                if (totals.expense > 0)
                  Text(tr('Gastos: {}', [currency.format(totals.expense)]),
                      style: TextStyle(color: context.cashColors.expense)),
              ],
            ),
          ),
        if (_isOffline)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
                tr('Sin conexión: solo se buscó en los movimientos más recientes, guardados en este dispositivo.')),
          ),
        const SizedBox(height: 12),
      ],
    );
  }

  static Map<int, String> get _typeNames => {2: tr('Gastos'), 1: tr('Ingresos'), 3: tr('Transferencias')};

  static String? _shown(String? name) => name == null ? null : trFilled(name);

  String? get _daysText {
    final (from, to) = (_filter.from, _filter.to);
    if (from == null || to == null) return null;
    if (from == DateTime(from.year) && to == DateTime(from.year, 12, 31)) {
      return '${from.year}';
    }
    return from.day == 1 && to == DateTime(from.year, from.month + 1, 0)
        ? '${monthName(from)} ${from.year}'
        : '${_day.format(from)} a ${_day.format(to)}';
  }

  Future<(DateTime, DateTime)?> _pickDays() async {
    final today = ref.read(todayProvider);
    final (from, to) = (_filter.from, _filter.to);
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2000),
      lastDate: DateTime(today.year + 1, 12, 31),
      initialDateRange:
          from == null || to == null ? null : DateTimeRange(start: from, end: to),
      helpText: tr('Elige el primer y el último día'),
    );
    return picked == null ? null : (picked.start, picked.end);
  }

  /// Lo que va después del último: más movimientos, un error, o el aviso de que no hay.
  Widget _end(BuildContext context) {
    if (_error case final error?) {
      return Column(
        children: [
          Text(error, textAlign: TextAlign.center),
          const SizedBox(height: 8),
          FilledButton.tonal(
              onPressed: () => _load(replace: _items.isEmpty),
              child: Text(tr('Intentar otra vez'))),
        ],
      );
    }
    if (_isLoading) {
      return const Padding(
        padding: EdgeInsets.all(16),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    if (_next != null) {
      // Esta parte solo se construye cuando está por verse.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_isLoading && _next != null) _load(replace: false);
      });
      return const SizedBox(height: 72);
    }
    if (_items.isNotEmpty) return const SizedBox.shrink();
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          children: [
            Icon(Icons.search_off,
                size: 40, color: context.scheme.onSurfaceVariant),
            const SizedBox(height: 8),
            Text(
              _filter.isEmpty
                  ? tr('Todavía no hay movimientos.')
                  : tr('Ningún movimiento cumple lo que buscas.'),
              textAlign: TextAlign.center,
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
            if (!_filter.isEmpty) ...[
              const SizedBox(height: 8),
              TextButton(
                onPressed: () {
                  _textCtrl.clear();
                  _use(const MovementFilter());
                },
                child: Text(tr('Quitar los filtros')),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Un filtro con sus opciones. Muestra la elegida, con un botón para quitarla.
class _FilterChip<T> extends StatelessWidget {
  final String name;

  /// Lo elegido, como se lee y como se guarda.
  final String? value;
  final T? chosen;

  /// Cada una con lo que se lee, que en inglés puede ser igual en dos.
  final List<(String, T)> options;

  /// Una opción más, que pide el valor de otra forma.
  final (String, Future<T?> Function())? other;
  final void Function(T? value) onChanged;

  const _FilterChip(
      {required this.name,
      required this.value,
      required this.chosen,
      required this.options,
      this.other,
      required this.onChanged});

  Future<void> _choose(BuildContext context) => showAdaptiveSheetOrDialog(
        context: context,
        child: Builder(
          builder: (sheet) => Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(name,
                  style: const TextStyle(
                      fontSize: 20, fontWeight: FontWeight.bold)),
              const SizedBox(height: 8),
              for (final (label, option) in options)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(label),
                  selected: option == chosen,
                  trailing: option == chosen ? const Icon(Icons.check) : null,
                  onTap: () {
                    Navigator.pop(sheet);
                    onChanged(option);
                  },
                ),
              if (other case (final label, final ask))
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(label),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () async {
                    Navigator.pop(sheet);
                    final picked = await ask();
                    if (picked != null) onChanged(picked);
                  },
                ),
            ],
          ),
        ),
      );

  @override
  Widget build(BuildContext context) => InputChip(
        label: Text(value ?? name),
        avatar: value == null ? const Icon(Icons.expand_more, size: 18) : null,
        selected: value != null,
        showCheckmark: false,
        materialTapTargetSize: MaterialTapTargetSize.padded,
        tooltip: value == null ? tr('Filtrar por {}', [name.toLowerCase()]) : '$name: $value',
        onPressed: () => _choose(context),
        deleteButtonTooltipMessage: tr('Quitar {}', [name]),
        onDeleted: value == null ? null : () => onChanged(null),
      );
}
