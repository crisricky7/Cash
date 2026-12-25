import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import 'api_client.dart';
import 'household_actions.dart';
import 'models.dart';
import 'money.dart';
import 'providers.dart';

// ============================================================================
// MODAL MANUAL (GASTO | INGRESO | RECARGAR BILLETERA / TRANSFERIR CON PERSISTENCIA)
// ============================================================================
class ManualTxFormModal extends ConsumerStatefulWidget {
  final int initialType;
  final TxItem? existing;
  const ManualTxFormModal({super.key, this.initialType = 2, this.existing});
  @override
  ConsumerState<ManualTxFormModal> createState() => _ManualTxFormModalState();
}

class _ManualTxFormModalState extends ConsumerState<ManualTxFormModal> {
  late final _existing = widget.existing;
  late final _amountCtrl =
      TextEditingController(text: _existing?.amount.toStringAsFixed(2));
  late final _descCtrl = TextEditingController(text: _existing?.description);
  late int _type = _existing?.type ?? widget.initialType;
  late String? _selectedCategory = _existing?.categoryName;
  late String? _selectedAccount = _existing?.accountName;
  late String? _destinationAccount = _existing?.destinationAccountName;
  late String? _selectedMember = _existing?.memberName;
  late DateTime _date = _existing?.date ?? DateTime.now();

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2000),
      lastDate: _date.isAfter(now) ? _date : now,
    );
    if (picked == null) return;
    setState(() => _date = DateTime(
        picked.year, picked.month, picked.day, _date.hour, _date.minute));
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(authSessionProvider);
    final members = ref.watch(householdMembersProvider);
    final accounts = ref.watch(moneyAccountsProvider);
    // Un movimiento viejo puede nombrar una cuenta, categoría o persona que ya se quitó.
    List<String> withOld(Iterable<String> names, String? old) =>
        {...names, if (old != null && old.isNotEmpty) old}.toList();
    final accountNames =
        withOld(accounts.map((a) => a.name), _existing?.accountName);
    final destinationNames =
        withOld(accounts.map((a) => a.name), _existing?.destinationAccountName);
    final memberNames =
        withOld(members.map((m) => m.name), _existing?.memberName);
    final categoryNames = withOld(
        ref
            .watch(categoriesProvider)
            .where((c) => c.type == (_type == 1 ? 1 : 2))
            .map((c) => c.name),
        _existing?.categoryName);
    String accountLabel(String name) {
      final account = accounts.where((a) => a.name == name).firstOrNull;
      return account == null
          ? name
          : '$name (\$${account.balance.toStringAsFixed(2)})';
    }

    if (_selectedAccount == null ||
        !accountNames.contains(_selectedAccount)) {
      _selectedAccount = accounts.isNotEmpty ? accounts.first.name : null;
    }
    if (_destinationAccount == null ||
        !destinationNames.contains(_destinationAccount) ||
        _destinationAccount == _selectedAccount) {
      final wallet =
          accounts.where((a) => a.type == 'Billetera Digital').firstOrNull;
      _destinationAccount =
          (wallet != null && wallet.name != _selectedAccount)
              ? wallet.name
              : (accounts.length > 1 ? accounts[1].name : _selectedAccount);
    }
    if (_selectedCategory == null ||
        !categoryNames.contains(_selectedCategory)) {
      _selectedCategory = categoryNames.firstOrNull;
    }
    if (_selectedMember == null ||
        !memberNames.contains(_selectedMember)) {
      _selectedMember =
          members.isNotEmpty ? members.first.name : (user?.fullName ?? 'Titular');
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          _existing != null
              ? (_type == 3
                  ? 'Editar transferencia'
                  : _type == 1
                      ? 'Editar ingreso'
                      : 'Editar gasto')
              : _type == 3
              ? 'Recargar Billetera / Transferir'
              : 'Registrar Movimiento Real',
          style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 14),
        // El tipo no cambia al editar. Para eso se elimina y se anota otra vez.
        if (_existing == null) SegmentedButton<int>(
          segments: const [
            ButtonSegment(value: 2, label: Text('Gasto')),
            ButtonSegment(value: 1, label: Text('Ingreso')),
            ButtonSegment(value: 3, label: Text('Transferir')),
          ],
          selected: {_type},
          onSelectionChanged: (v) => setState(() => _type = v.first),
        ),
        const SizedBox(height: 14),
        TextField(
          controller: _amountCtrl,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: const InputDecoration(
            labelText: 'Monto (USD)',
            prefixIcon: Icon(Icons.attach_money),
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _descCtrl,
          decoration: const InputDecoration(labelText: 'Descripción'),
        ),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          style: OutlinedButton.styleFrom(
              padding: const EdgeInsets.symmetric(vertical: 14)),
          onPressed: _pickDate,
          icon: const Icon(Icons.event, size: 18),
          label: Text(DateUtils.isSameDay(_date, DateTime.now())
              ? 'Fecha: hoy'
              : 'Fecha: ${DateFormat('dd/MM/yyyy').format(_date)}'),
        ),
        const SizedBox(height: 12),
        if (accountNames.isNotEmpty)
          DropdownButtonFormField<String>(
            value: _selectedAccount,
            isExpanded: true,
            decoration: InputDecoration(
              labelText:
                  _type == 3 ? 'Cuenta Origen' : 'Cuenta o Billetera Digital',
            ),
            items: accountNames
                .map((name) => DropdownMenuItem(
                      value: name,
                      child: Text(accountLabel(name),
                          overflow: TextOverflow.ellipsis),
                    ))
                .toList(),
            onChanged: (v) => setState(() => _selectedAccount = v),
          ),
        const SizedBox(height: 12),
        if (_type == 3 && destinationNames.isNotEmpty)
          DropdownButtonFormField<String>(
            value: _destinationAccount,
            isExpanded: true,
            decoration:
                const InputDecoration(labelText: 'Cuenta o Billetera Destino'),
            items: destinationNames
                .map((name) => DropdownMenuItem(
                      value: name,
                      child: Text(accountLabel(name),
                          overflow: TextOverflow.ellipsis),
                    ))
                .toList(),
            onChanged: (v) => setState(() => _destinationAccount = v),
          )
        else if (categoryNames.isNotEmpty)
          DropdownButtonFormField<String>(
            value: _selectedCategory,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Categoría'),
            items: categoryNames
                .map((name) => DropdownMenuItem(
                      value: name,
                      child: Text(name, overflow: TextOverflow.ellipsis),
                    ))
                .toList(),
            onChanged: (v) => setState(() => _selectedCategory = v),
          ),
        if (!AppConfig.isShared && memberNames.length > 1) ...[
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            value: _selectedMember,
            isExpanded: true,
            decoration:
                const InputDecoration(labelText: 'Registrado por Integrante'),
            items: memberNames
                .map((name) => DropdownMenuItem(value: name, child: Text(name)))
                .toList(),
            onChanged: (v) => setState(() => _selectedMember = v),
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
                label: 'Guardar',
                onPressed: () async {
                  final amt = parseAmount(_amountCtrl.text) ?? 0;
                  final description = _descCtrl.text.trim();
                  final isTransfer = _type == 3;
                  if (amt <= 0 || _selectedAccount == null || user == null) {
                    return;
                  }
                  if (isTransfer
                      ? _destinationAccount == null ||
                          _destinationAccount == _selectedAccount
                      : _selectedCategory == null) return;
                  final movement = TxItem(
                    id: _existing?.id ?? newLocalId(),
                    description: description.isNotEmpty
                        ? description
                        : isTransfer
                            ? 'Transferencia'
                            : _selectedCategory!,
                    amount: amt,
                    type: _type,
                    categoryName:
                        isTransfer ? 'Transferencia' : _selectedCategory!,
                    accountName: _selectedAccount!,
                    destinationAccountName:
                        isTransfer ? _destinationAccount : null,
                    memberName: _selectedMember ?? user.fullName,
                    memberId: _existing?.memberId,
                    date: _date,
                    billId: _existing?.billId,
                    installmentId: _existing?.installmentId,
                  );
                  final actions = ref.read(householdActionsProvider);
                  final saved = await runAction(
                    context,
                    () => _existing != null
                        ? actions.updateMovement(_existing, movement)
                        : actions.addMovement(movement),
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
