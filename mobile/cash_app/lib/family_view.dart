import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import 'account_dialogs.dart';
import 'api_client.dart';
import 'backup.dart';
import 'common_widgets.dart';
import 'household_actions.dart';
import 'household_cards.dart';
import 'models.dart';
import 'money.dart';
import 'planning.dart';
import 'providers.dart';
import 'theme.dart';
import 'updates.dart';

// ============================================================================
// PESTAÑA 4: FAMILIA
// ============================================================================
class FamilyView extends ConsumerStatefulWidget {
  const FamilyView({super.key});

  @override
  ConsumerState<FamilyView> createState() =>
      _FamilyViewState();
}

class _FamilyViewState
    extends ConsumerState<FamilyView> {
  final _inviteNameCtrl = TextEditingController();
  final _inviteEmailCtrl = TextEditingController();

  Future<void> _addPerson() async {
    final name = _inviteNameCtrl.text.trim();
    final email = _inviteEmailCtrl.text.trim().toLowerCase();
    if (name.isEmpty || (AppConfig.isShared && !email.contains('@'))) {
      _tell(AppConfig.isShared
          ? 'Ingresa el nombre y un correo electrónico válido.'
          : 'Ingresa el nombre.');
      return;
    }
    final actions = ref.read(householdActionsProvider);
    String? link;
    final saved = await runAction(context, () async {
      if (AppConfig.isShared) {
        link = await actions.invite(name, email);
      } else {
        await actions.addLocalMember(name);
      }
    });
    if (!saved || !mounted) return;
    _inviteNameCtrl.clear();
    _inviteEmailCtrl.clear();
    if (link != null) await _copyLink(link!, name);
  }

  Future<void> _copyLink(String link, String name) async {
    await Clipboard.setData(ClipboardData(text: link));
    if (mounted) _tell('Enlace copiado. Envíaselo a $name; vence en 7 días.');
  }

  void _tell(String message) => ScaffoldMessenger.of(context)
      .showSnackBar(SnackBar(content: Text(message)));

  @override
  Widget build(BuildContext context) {
    final canInvite = ref.watch(canInviteProvider);
    final members = ref.watch(householdMembersProvider);
    final pendingInvites = ref.watch(pendingInvitationsProvider);
    final isFamily = ref.watch(isFamilyModeProvider);
    final allTx = ref.watch(transactionsListProvider);
    final currency = NumberFormat.currency(symbol: '\$', decimalDigits: 2);

    final spent =
        spentByMember(members, transactionsInMonth(allTx, DateTime.now()));

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 104),
      children: [
        Card(
          elevation: 0,
          color: Theme.of(context).colorScheme.primaryContainer,
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      isFamily ? Icons.diversity_3 : Icons.person_pin,
                      color: Theme.of(context).colorScheme.onPrimaryContainer,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        isFamily
                            ? 'Modo Familiar Activo (${members.length} personas compartiendo)'
                            : 'Modo Personal Activo (1 sola persona registrada)',
                        style: const TextStyle(
                            fontSize: 16, fontWeight: FontWeight.bold),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  isFamily
                      ? 'Los gastos de todas las personas se suman y se calcula cuánto corresponde a cada una.'
                      : 'Cuando haya más de una persona, verás los gastos de cada una y el reparto.',
                  style: const TextStyle(fontSize: 12),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 18),

        if (canInvite)
        Card(
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Text(
                          AppConfig.isShared
                              ? 'Invitar a tu hogar'
                              : 'Agregar una persona',
                          style: const TextStyle(
                              fontSize: 17, fontWeight: FontWeight.bold)),
                    ),
                    Chip(
                      visualDensity: VisualDensity.compact,
                      label: Text(
                        '${members.length} de $maxHouseholdMembers',
                        style: const TextStyle(
                            fontWeight: FontWeight.bold, fontSize: 12),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _inviteNameCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Nombre del Familiar',
                    prefixIcon: Icon(Icons.badge_outlined),
                    isDense: true,
                  ),
                ),
                if (AppConfig.isShared) ...[
                const SizedBox(height: 10),
                TextField(
                  controller: _inviteEmailCtrl,
                  keyboardType: TextInputType.emailAddress,
                  decoration: const InputDecoration(
                    labelText: 'Correo Electrónico del Familiar',
                    prefixIcon: Icon(Icons.mail_outline),
                    isDense: true,
                  ),
                ),
                ] else
                  Padding(
                    padding: EdgeInsets.only(top: 8),
                    child: Text(
                        'Sirve para anotar quién hizo cada gasto en este dispositivo.',
                        style: TextStyle(fontSize: 12, color: context.scheme.onSurfaceVariant)),
                  ),
                const SizedBox(height: 14),
                SaveButton(
                  onPressed: _addPerson,
                  label: AppConfig.isShared ? 'Crear invitación' : 'Agregar',
                ),
              ],
            ),
          ),
        ),

        if (pendingInvites.isNotEmpty) ...[
          const SizedBox(height: 16),
          const Text('Invitaciones Pendientes de Aceptación',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          ...pendingInvites.map((inv) => Card(
                margin: const EdgeInsets.only(bottom: 8),
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Wrap(
                    spacing: 12,
                    runSpacing: 10,
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('✉️ ${inv.invitedName} (${inv.invitedEmail})',
                              style:
                                  const TextStyle(fontWeight: FontWeight.bold)),
                          Text('Todavía no se une',
                              style:
                                  TextStyle(fontSize: 12, color: context.scheme.onSurfaceVariant)),
                        ],
                      ),
                      Wrap(
                        spacing: 8,
                        children: [
                          FilledButton.tonalIcon(
                            onPressed: () => _copyLink(
                                invitationLink(inv.token, inv.invitedEmail),
                                inv.invitedName),
                            icon: const Icon(Icons.copy, size: 18),
                            label: const Text('Copiar enlace'),
                          ),
                          TextButton(
                            onPressed: () => runAction(
                                context,
                                () => ref.read(householdActionsProvider)
                                    .cancelInvitation(inv)),
                            child: const Text('Cancelar'),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              )),
        ],
        const SizedBox(height: 18),

        const Text('Integrantes Activos en la Cuenta',
            style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
        const SizedBox(height: 8),
        ...members.map((m) {
          final memberSpent = spent[m.id] ?? 0;
          return Card(
            margin: const EdgeInsets.only(bottom: 8),
            child: ItemTile(
              leading: CircleAvatar(child: Text(m.name[0])),
              title: Text(m.name,
                  style: const TextStyle(fontWeight: FontWeight.bold)),
              subtitle: Text(
                  '${m.email.isEmpty ? '' : '${m.email} • '}Gastos registrados: ${currency.format(memberSpent)}'),
              trailing: m.isOwner
                  ? const Chip(label: Text('Titular'))
                  : MemberMenu(member: m),
            ),
          );
        }),

        const SplitCard(),
        if (AppConfig.isShared && !isFamily) const JoinHouseholdCard(),
        const RecoveryCodeCard(),
        const BackupCard(),
        const AndroidAppCard(),
      ],
    );
  }
}
