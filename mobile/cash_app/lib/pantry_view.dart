import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import 'account_dialogs.dart';
import 'common_widgets.dart';
import 'household_actions.dart';
import 'language.dart';
import 'loans.dart';
import 'pantry.dart';
import 'providers.dart';
import 'shopping.dart';
import 'theme.dart';

String _levelName(PantryLevel level) => switch (level) {
      PantryLevel.enough => tr('Hay'),
      PantryLevel.low => tr('Queda poco'),
      PantryLevel.out => tr('Se acabó'),
    };

/// Cuándo caduca [item]. Null si no se sabe.
String? _expiry(PantryItem item, DateTime today) {
  final days = item.daysLeft(today);
  return switch (days) {
    null => null,
    0 => tr('Caduca hoy'),
    1 => tr('Caduca mañana'),
    -1 => tr('Caducó ayer'),
    < 0 => tr('Caducó hace {} días', [-days]),
    <= 7 => tr('Caduca en {} días', [days]),
    _ => tr('Caduca el {}', [DateFormat('dd/MM/yyyy').format(item.expiresOn!)]),
  };
}

/// El acceso a la despensa desde Hoy. Va en la misma tarjeta que la lista de compras.
class PantryTile extends ConsumerWidget {
  const PantryTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final items = ref.watch(pantryProvider);
    final today = ref.watch(todayProvider);
    final missing = items.where((i) => i.needsRestock).length;
    final soon = items.where((i) => i.expiresSoon(today)).length;
    final expired = items.where((i) => i.isExpired(today)).length;
    final notes = [
      if (expired > 0) tr('Caducados: {}', [expired]),
      if (soon > 0) tr('Por caducar: {}', [soon]),
      if (missing > 0) tr('Por reponer: {}', [missing]),
    ];
    return ListTile(
      leading:
          Icon(Icons.kitchen_outlined, color: context.scheme.primary),
      title: Text(tr('Despensa'),
          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
      subtitle: Text(
          items.isEmpty
              ? tr('Anota lo que hay en casa')
              : notes.isEmpty
                  ? tr('No falta nada')
                  : notes.join(' • '),
          style:
              expired > 0 ? TextStyle(color: context.scheme.error) : null),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => openPantry(context),
    );
  }
}

Future<void> openPantry(BuildContext context) => Navigator.of(context)
    .push(MaterialPageRoute<void>(builder: (_) => const PantryPage()));

class PantryPage extends ConsumerStatefulWidget {
  const PantryPage({super.key});
  @override
  ConsumerState<PantryPage> createState() => _PantryPageState();
}

class _PantryPageState extends ConsumerState<PantryPage> {
  final _textCtrl = TextEditingController();
  final _focus = FocusNode();
  bool _busy = false;

  @override
  void dispose() {
    _textCtrl.dispose();
    _focus.dispose();
    super.dispose();
  }

  /// Una cosa a la vez, para que dos toques no agreguen lo mismo dos veces.
  Future<bool> _run(Future<void> Function() action) async {
    if (_busy) return false;
    setState(() => _busy = true);
    final done = await runAction(context, action);
    if (mounted) setState(() => _busy = false);
    return done && mounted;
  }

  Future<void> _addText() async {
    final text = _textCtrl.text;
    // Lo que queda no se cuenta, así que de "2 kg de arroz" se guarda el arroz.
    final names = [
      for (final i in const ShoppingList().parse(text)) i.name
    ];
    if (names.isEmpty) return;
    if (!await _run(() => ref.read(pantryActionsProvider).add(names))) return;
    if (_textCtrl.text == text) _textCtrl.clear();
    _focus.requestFocus();
  }

  /// Lo que otra persona ya puso en la lista no se repite. Con [app], porque esta página puede cerrarse mientras tanto.
  Future<bool> _buy(ProviderContainer app, Iterable<PantryItem> items) async {
    final list = app.read(shoppingProvider);
    final missing = [
      for (final i in items)
        if (list.find(i.name) == null) list.again(i.name)
    ];
    if (missing.isEmpty) return false;
    await app.read(shoppingActionsProvider).add(missing);
    return true;
  }

  Future<void> _setLevel(PantryItem item, PantryLevel level) async {
    if (level == item.level) return;
    final app = ProviderScope.containerOf(context, listen: false);
    final navigator = Navigator.of(context).context;
    var added = false;
    final done = await _run(() async {
      // En un hogar compartido, esto también trae la lista como está ahora.
      await app.read(pantryActionsProvider).setLevel(item, level);
      if (level != PantryLevel.enough) added = await _buy(app, [item]);
    });
    if (!done) return;
    final onList = app.read(shoppingProvider).find(item.name);
    if (added) {
      _notify(tr('{} está en la lista de compras.', [item.name]));
    } else if (level == PantryLevel.enough && onList != null) {
      // Puede hacer falta más, así que la persona decide. El aviso puede seguir ahí cuando esta página ya se cerró.
      _notify(tr('{} sigue en la lista de compras.', [item.name]),
          action: SnackBarAction(
              label: tr('Quitar'),
              onPressed: () => runAction(navigator,
                  () => app.read(shoppingActionsProvider).delete(onList))));
    }
  }

  void _notify(String text, {SnackBarAction? action}) =>
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(
            content: Text(text),
            action: action,
            persist: false,
            duration: const Duration(seconds: 5)));

  @override
  Widget build(BuildContext context) {
    // Si la sesión se cierra, esta página no debe quedar encima de la entrada.
    ref.listen(authSessionProvider, (_, user) {
      if (user == null) {
        Navigator.of(context).popUntil((route) => route.isFirst);
      }
    });
    final today = ref.watch(todayProvider);
    final items = sortedPantry(ref.watch(pantryProvider), today);
    final list = ref.watch(shoppingProvider);
    final error = ref.watch(syncStatusProvider).error;
    final suggestions = list.frequent
        .where((s) => !items.any((i) => isSameProduct(i.name, s.name)))
        .take(8)
        .toList();
    final toBuy = items
        .where((i) => i.needsRestock && list.find(i.name) == null)
        .toList();

    return Scaffold(
      appBar: AppBar(title: Text(tr('Despensa'))),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 700),
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              if (error != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Text(error,
                      style: TextStyle(color: context.scheme.error)),
                ),
              TextField(
                controller: _textCtrl,
                focusNode: _focus,
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => _addText(),
                decoration: InputDecoration(
                  labelText: tr('Agregar lo que hay en casa'),
                  hintText: tr('Arroz, aceite, jabón'),
                  suffixIcon: IconButton(
                    tooltip: tr('Agregar'),
                    icon: const Icon(Icons.add),
                    onPressed: _busy ? null : _addText,
                  ),
                ),
              ),
              if (suggestions.isNotEmpty) ...[
                const SizedBox(height: 14),
                Text(tr('Lo que sueles comprar'),
                    style: TextStyle(
                        fontSize: 12, color: context.scheme.onSurfaceVariant)),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    for (final s in suggestions)
                      ActionChip(
                        avatar: const Icon(Icons.add, size: 16),
                        label: Text(s.name),
                        onPressed: _busy
                            ? null
                            : () => _run(() => ref
                                .read(pantryActionsProvider)
                                .add([s.name])),
                      ),
                  ],
                ),
              ],
              const SizedBox(height: 14),
              Text(
                  items.isEmpty
                      ? tr('La despensa está vacía. Escribe lo que siempre tienes en casa y separa varios productos con comas.')
                      : tr('Cuando algo se acabe o quede poco, cámbialo aquí y pasa a la lista de compras. Al registrar la compra, vuelve a "Hay".'),
                  textAlign: items.isEmpty ? TextAlign.center : null,
                  style: items.isEmpty
                      ? null
                      : TextStyle(
                          fontSize: 12,
                          color: context.scheme.onSurfaceVariant)),
              if (toBuy.isNotEmpty) ...[
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: _busy
                      ? null
                      : () => _run(() => _buy(
                          ProviderScope.containerOf(context, listen: false),
                          toBuy)),
                  icon: const Icon(Icons.add_shopping_cart),
                  label: Text(tr('Pasar a la lista de compras ({})', [toBuy.length])),
                ),
              ],
              for (final level in PantryLevel.values.reversed)
                if (items.any((i) => i.level == level)) ...[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(4, 16, 4, 8),
                    child: Semantics(
                      header: true,
                      child: Text(_levelName(level),
                          style: const TextStyle(
                              fontWeight: FontWeight.bold, fontSize: 15)),
                    ),
                  ),
                  for (final item in items.where((i) => i.level == level))
                    _tile(item, today, list),
                ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _tile(PantryItem item, DateTime today, ShoppingList list) {
    final details = [
      if (_expiry(item, today) case final text?) text,
      if (list.find(item.name) != null) tr('En la lista de compras'),
    ].join(' • ');
    return Card(
      key: ValueKey(item.id),
      margin: const EdgeInsets.only(bottom: 8),
      clipBehavior: Clip.antiAlias,
      child: ItemTile(
        leading: Icon(switch (item.level) {
          PantryLevel.enough => Icons.check_circle_outline,
          PantryLevel.low => Icons.hourglass_bottom,
          PantryLevel.out => Icons.remove_shopping_cart_outlined,
        }, color: context.scheme.primary),
        title: Text(item.name),
        subtitle: details.isEmpty
            ? null
            : Text(details,
                style: item.isExpired(today)
                    ? TextStyle(color: context.scheme.error)
                    : null),
        // Aparte, para que un lector de pantalla distinga este botón de tocar el producto.
        trailing: Semantics(
          container: true,
          child: PopupMenuButton<PantryLevel>(
            tooltip: tr('Cuánto queda de {}', [item.name]),
            enabled: !_busy,
            initialValue: item.level,
            onSelected: (level) => _setLevel(item, level),
            itemBuilder: (_) => [
              for (final level in PantryLevel.values)
                PopupMenuItem(value: level, child: Text(_levelName(level))),
            ],
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(
                      child: Text(_levelName(item.level),
                          style: TextStyle(color: context.scheme.primary))),
                  Icon(Icons.arrow_drop_down, color: context.scheme.primary),
                ],
              ),
            ),
          ),
        ),
        onTap: () => showAdaptiveSheetOrDialog(
            context: context, child: _PantryItemForm(item)),
      ),
    );
  }
}

class _PantryItemForm extends ConsumerStatefulWidget {
  final PantryItem item;
  const _PantryItemForm(this.item);
  @override
  ConsumerState<_PantryItemForm> createState() => _PantryItemFormState();
}

class _PantryItemFormState extends ConsumerState<_PantryItemForm> {
  late final _nameCtrl = TextEditingController(text: widget.item.name);
  late DateTime? _expiresOn = widget.item.expiresOn;
  String? _error;

  @override
  void dispose() {
    _nameCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final name = _nameCtrl.text.trim();
    if (name.isEmpty) {
      setState(() => _error = tr('Escribe un nombre.'));
      return;
    }
    final saved = await runAction(
        context,
        () => ref
            .read(pantryActionsProvider)
            .update(PantryItem(widget.item.id, name, expiresOn: _expiresOn)));
    if (saved && mounted) Navigator.pop(context);
  }

  Future<void> _delete() async {
    if (!await confirmAction(context,
        title: tr('Quitar de la despensa'),
        message: tr('¿Quitar {} de la despensa?', [widget.item.name]),
        action: tr('Quitar'))) return;
    if (!mounted) return;
    final deleted = await runAction(
        context, () => ref.read(pantryActionsProvider).delete(widget.item));
    if (deleted && mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(tr('Editar producto'),
              style:
                  const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
          const SizedBox(height: 14),
          TextField(
              controller: _nameCtrl,
              maxLength: 100,
              decoration:
                  InputDecoration(labelText: tr('Producto'), counterText: '')),
          const SizedBox(height: 12),
          DueDateField(
              value: _expiresOn,
              onChanged: (date) => setState(() => _expiresOn = date),
              emptyLabel: tr('Poner fecha de caducidad (opcional)'),
              labelOf: (date) => tr('Caduca el {}', [date])),
          if (_error != null) ...[
            const SizedBox(height: 12),
            Text(_error!, style: TextStyle(color: context.scheme.error)),
          ],
          const SizedBox(height: 20),
          SaveButton(onPressed: _save, label: tr('Guardar')),
          TextButton(
              onPressed: _delete, child: Text(tr('Quitar de la despensa'))),
        ],
      );
}
