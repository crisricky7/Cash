import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'account_dialogs.dart';
import 'household_actions.dart';
import 'common_widgets.dart';
import 'language.dart';
import 'payments.dart';
import 'money.dart';
import 'offline.dart';
import 'pantry_view.dart';
import 'providers.dart';
import 'shopping.dart';
import 'theme.dart';


/// El acceso a la lista y a la despensa desde Hoy.
class ShoppingCard extends ConsumerWidget {
  const ShoppingCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final items = ref.watch(shoppingProvider).items;
    final total = ShoppingItem.total(items);
    return Card(
      margin: const EdgeInsets.only(top: 16),
      clipBehavior: Clip.antiAlias,
      child: Column(children: [
        ListTile(
          leading: Icon(Icons.shopping_cart_outlined,
              color: context.scheme.primary),
          title: Text(tr('Lista de compras'),
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
          subtitle: Text(items.isEmpty
              ? tr('Anota lo que falta en casa')
              : [
                  tr('{} por comprar', [items.length]),
                  if (total > 0) tr('cerca de {}', [currency.format(total)])
                ].join(' • ')),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const ShoppingPage())),
        ),
        const Divider(height: 1),
        const PantryTile(),
      ]),
    );
  }
}

class ShoppingPage extends ConsumerStatefulWidget {
  const ShoppingPage({super.key});
  @override
  ConsumerState<ShoppingPage> createState() => _ShoppingPageState();
}

class _ShoppingPageState extends ConsumerState<ShoppingPage> {
  final _textCtrl = TextEditingController();
  final _focus = FocusNode();
  bool _adding = false;

  /// Lo que se está agregando. Si falla, el siguiente intento usa los mismos productos.
  (String, List<ShoppingItem>)? _attempt;

  @override
  void dispose() {
    _textCtrl.dispose();
    _focus.dispose();
    super.dispose();
  }

  Future<void> _add(List<ShoppingItem> items) async {
    if (_adding || items.isEmpty) return;
    setState(() => _adding = true);
    await runAction(
        context, () => ref.read(shoppingActionsProvider).add(items));
    if (mounted) setState(() => _adding = false);
  }

  Future<void> _addText() async {
    final text = _textCtrl.text;
    final items = _attempt?.$1 == text
        ? _attempt!.$2
        : ref.read(shoppingProvider).parse(text);
    _attempt = (text, items);
    if (_adding || items.isEmpty) return;
    setState(() => _adding = true);
    final added = await runAction(
        context, () => ref.read(shoppingActionsProvider).add(items));
    if (!mounted) return;
    setState(() => _adding = false);
    if (added) _attempt = null;
    if (added && _textCtrl.text == text) _textCtrl.clear();
    _focus.requestFocus();
  }

  void _checkout(List<ShoppingItem> items) {
    // Si se corta la conexión y la persona vuelve a tocar el botón, es la misma compra.
    final purchaseId = newMovementId();
    final categories = ref.read(categoriesProvider);
    showAdaptiveSheetOrDialog(
      context: context,
      child: PayFromAccountForm(
        title: items.length == 1
            ? tr('Registrar la compra de 1 producto')
            : tr('Registrar la compra de {} productos', [items.length]),
        amount: ShoppingItem.total(items),
        suggestedCategory: SmartInputParser.suggestCategory(
                'supermercado', categories, 2)
            ?.name,
        onPay: (account, category, amount) => ref
            .read(shoppingActionsProvider)
            .checkout(purchaseId, items, account, category, amount),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // Si la sesión se cierra, esta página no debe quedar encima de la entrada.
    ref.listen(authSessionProvider, (_, user) {
      if (user == null) {
        Navigator.of(context).popUntil((route) => route.isFirst);
      }
    });
    final list = ref.watch(shoppingProvider);
    final sync = ref.watch(syncStatusProvider);
    final checked = list.checked;
    final suggestions = list.suggestions.take(8).toList();

    return Scaffold(
      appBar: AppBar(title: Text(tr('Lista de compras'))),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 700),
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              if (sync.error != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Text(
                      tr('{} Puedes marcar productos, y se guardan cuando vuelva la conexión.', [sync.error!]),
                      style: TextStyle(color: context.scheme.error)),
                ),
              TextField(
                controller: _textCtrl,
                focusNode: _focus,
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => _addText(),
                decoration: InputDecoration(
                  labelText: tr('Agregar productos'),
                  hintText: tr('Leche, pan, 2 kg de arroz'),
                  suffixIcon: IconButton(
                    tooltip: tr('Agregar'),
                    icon: const Icon(Icons.add),
                    onPressed: _adding ? null : _addText,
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
                        onPressed: _adding ? null : () => _add([s]),
                      ),
                  ],
                ),
              ],
              const SizedBox(height: 14),
              if (list.items.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 32),
                  child: Text(
                      tr('La lista está vacía. Escribe lo que falta y separa varios productos con comas.'),
                      textAlign: TextAlign.center),
                ),
              for (final item in list.items)
                Card(
                  margin: const EdgeInsets.only(bottom: 8),
                  clipBehavior: Clip.antiAlias,
                  child: ListTile(
                    leading: Checkbox(
                      value: item.isChecked,
                      onChanged: (v) => runAction(
                          context,
                          () => ref
                              .read(shoppingActionsProvider)
                              .setChecked(item, v!)),
                    ),
                    title: Text(item.name,
                        style: item.isChecked
                            ? TextStyle(
                                color: context.scheme.onSurfaceVariant,
                                decoration: TextDecoration.lineThrough)
                            : null),
                    subtitle: _details(item),
                    trailing: IconButton(
                      tooltip: tr('Editar {}', [item.name]),
                      icon: const Icon(Icons.edit_outlined, size: 20),
                      onPressed: () => showAdaptiveSheetOrDialog(
                          context: context, child: _ItemForm(item)),
                    ),
                    onTap: () => runAction(
                        context,
                        () => ref
                            .read(shoppingActionsProvider)
                            .setChecked(item, !item.isChecked)),
                  ),
                ),
            ],
          ),
        ),
      ),
      bottomNavigationBar: list.items.isEmpty
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: FilledButton(
                  style: FilledButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 14)),
                  onPressed:
                      checked.isEmpty ? null : () => _checkout(checked),
                  child: Text(checked.isEmpty
                      ? tr('Marca lo que ya tienes en el carrito')
                      : tr('Registrar compra ({})', [checked.length])),
                ),
              ),
            ),
    );
  }

  Widget? _details(ShoppingItem item) {
    final text = [
      if (item.quantity.isNotEmpty) item.quantity,
      if (item.price != null) currency.format(item.price),
      if (ref.watch(isFamilyModeProvider) && item.addedBy.isNotEmpty)
        item.addedBy,
    ].join(' • ');
    return text.isEmpty ? null : Text(text);
  }
}

class _ItemForm extends ConsumerStatefulWidget {
  final ShoppingItem item;
  const _ItemForm(this.item);
  @override
  ConsumerState<_ItemForm> createState() => _ItemFormState();
}

class _ItemFormState extends ConsumerState<_ItemForm> {
  late final _nameCtrl = TextEditingController(text: widget.item.name);
  late final _quantityCtrl = TextEditingController(text: widget.item.quantity);
  late final _priceCtrl =
      TextEditingController(text: widget.item.price?.toStringAsFixed(2));
  String? _error;

  @override
  void dispose() {
    _nameCtrl.dispose();
    _quantityCtrl.dispose();
    _priceCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final name = _nameCtrl.text.trim();
    final price = parseAmount(_priceCtrl.text);
    if (name.isEmpty ||
        (_priceCtrl.text.trim().isNotEmpty && (price == null || price <= 0))) {
      setState(() => _error = tr('Escribe un nombre, y un precio válido o vacío.'));
      return;
    }
    final saved = await runAction(
        context,
        () => ref.read(shoppingActionsProvider).update(ShoppingItem(
            widget.item.id, name,
            quantity: _quantityCtrl.text.trim(), price: price)));
    if (saved && mounted) Navigator.pop(context);
  }

  Future<void> _delete() async {
    if (!await confirmAction(context,
        title: tr('Quitar de la lista'),
        message: tr('¿Quitar {} de la lista de compras?', [widget.item.name]),
        action: tr('Quitar'))) return;
    if (!mounted) return;
    final deleted = await runAction(context,
        () => ref.read(shoppingActionsProvider).delete(widget.item));
    if (deleted && mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(tr('Editar producto'),
              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
          const SizedBox(height: 14),
          TextField(
              controller: _nameCtrl,
              maxLength: 100,
              decoration: InputDecoration(
                  labelText: tr('Producto'), counterText: '')),
          const SizedBox(height: 12),
          TextField(
              controller: _quantityCtrl,
              maxLength: 40,
              decoration: InputDecoration(
                  labelText: tr('Cantidad (opcional)'),
                  hintText: '2 kg',
                  counterText: '')),
          const SizedBox(height: 12),
          TextField(
              controller: _priceCtrl,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(
                  labelText: tr('Precio total aproximado (opcional)'),
                  prefixIcon: const Icon(Icons.attach_money))),
          if (_error != null) ...[
            const SizedBox(height: 12),
            Text(_error!, style: TextStyle(color: context.scheme.error)),
          ],
          const SizedBox(height: 20),
          SaveButton(onPressed: _save, label: tr('Guardar')),
          TextButton(
              onPressed: _delete, child: Text(tr('Quitar de la lista'))),
        ],
      );
}
