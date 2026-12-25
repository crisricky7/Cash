
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'household_actions.dart';
import 'models.dart';
import 'money.dart';
import 'providers.dart';
import 'theme.dart';

// ============================================================================
// LECTOR DE FACTURAS ELECTRÓNICAS XML (SRI ECUADOR) Y FACTURA MANUAL
// ============================================================================
class RealInvoiceScannerModal extends ConsumerStatefulWidget {
  const RealInvoiceScannerModal({super.key});
  @override
  ConsumerState<RealInvoiceScannerModal> createState() =>
      _RealInvoiceScannerModalState();
}

class _RealInvoiceScannerModalState
    extends ConsumerState<RealInvoiceScannerModal> {
  final _xmlPasteCtrl = TextEditingController();
  final _merchantCtrl = TextEditingController();
  final _totalCtrl = TextEditingController();
  String? _selectedAccount;
  String? _selectedCategory;
  double? _iva;

  void _parseSriXml(String xmlContent) {
    final invoice = SriInvoice.parse(xmlContent);
        setState(() {
      _iva = invoice.iva;
      if (invoice.merchant != null) _merchantCtrl.text = invoice.merchant!;
      if (invoice.total != null) {
        _totalCtrl.text = invoice.total!.toStringAsFixed(2);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(authSessionProvider);
    final accounts = ref.watch(moneyAccountsProvider);
    final categories =
        ref.watch(categoriesProvider).where((c) => c.type == 2).toList();

    final total = parseAmount(_totalCtrl.text) ?? 0.0;

    if (_selectedAccount == null ||
        !accounts.any((a) => a.name == _selectedAccount)) {
      _selectedAccount = accounts.isNotEmpty ? accounts.first.name : null;
    }
    if (_selectedCategory == null ||
        !categories.any((c) => c.name == _selectedCategory)) {
      _selectedCategory = categories.isNotEmpty ? categories.first.name : null;
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Icon(Icons.receipt_long, color: context.scheme.primary),
            SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Lector Real de Facturas (XML SRI / Manual)',
                      style:
                          TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                  Text(
                      'Pega el XML de tu factura electrónica o ingresa el comercio y total',
                      style: TextStyle(fontSize: 12, color: context.scheme.onSurfaceVariant)),
                ],
              ),
            ),
          ],
        ),
        const Divider(height: 22),
        TextField(
          controller: _xmlPasteCtrl,
          maxLines: 2,
          onChanged: _parseSriXml,
          decoration: const InputDecoration(
            labelText: 'Opcional: Pega aquí el contenido XML de la factura SRI',
            hintText: '<factura>...<razonSocial>Comercio</razonSocial><importeTotal>45.00</importeTotal>...',
            prefixIcon: Icon(Icons.code),
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _merchantCtrl,
          onChanged: (_) => setState(() {}),
          decoration: const InputDecoration(
            labelText: 'Comercio / Emisor de la Factura',
            prefixIcon: Icon(Icons.storefront),
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _totalCtrl,
          onChanged: (_) => setState(() {}),
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: const InputDecoration(
            labelText: 'Valor Total Factura (USD)',
            prefixIcon: Icon(Icons.attach_money),
          ),
        ),
        const SizedBox(height: 12),
        if (accounts.isNotEmpty)
          DropdownButtonFormField<String>(
            value: _selectedAccount,
            isExpanded: true,
            decoration:
                const InputDecoration(labelText: 'Cuenta o Billetera de Pago'),
            items: accounts
                .map((a) => DropdownMenuItem(
                      value: a.name,
                      child: Text('${a.name} (${a.type})',
                          overflow: TextOverflow.ellipsis),
                    ))
                .toList(),
            onChanged: (v) => setState(() => _selectedAccount = v),
          ),
        const SizedBox(height: 12),
        if (categories.isNotEmpty)
          DropdownButtonFormField<String>(
            value: _selectedCategory,
            isExpanded: true,
            decoration: const InputDecoration(
                labelText: 'Rubro de Gasto / Deducible'),
            items: categories
                .map((c) => DropdownMenuItem(
                      value: c.name,
                      child: Text(c.name, overflow: TextOverflow.ellipsis),
                    ))
                .toList(),
            onChanged: (v) => setState(() => _selectedCategory = v),
          ),
        const SizedBox(height: 14),
        if (_iva != null)
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: context.scheme.secondaryContainer,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Text(
            'IVA según el XML: \$${_iva!.toStringAsFixed(2)} USD',
            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
          ),
        ),
        const SizedBox(height: 20),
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
                label: 'Guardar factura',
                onPressed: () async {
                  if (total <= 0 ||
                      _selectedAccount == null ||
                      _selectedCategory == null ||
                      user == null) return;
                  final merchant = _merchantCtrl.text.trim().isEmpty
                      ? 'Factura Electrónica'
                      : _merchantCtrl.text.trim();
                  final saved = await runAction(
                    context,
                    () => ref.read(householdActionsProvider).addMovement(TxItem(
                          id: newLocalId(),
                          description: _iva == null
                              ? merchant
                              : '$merchant (IVA: \$${_iva!.toStringAsFixed(2)})',
                          amount: total,
                          type: 2,
                          categoryName: _selectedCategory!,
                          accountName: _selectedAccount!,
                          memberName: user.fullName,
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
