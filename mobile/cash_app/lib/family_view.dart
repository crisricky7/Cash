import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'account_dialogs.dart';
import 'api_client.dart';
import 'app_name.dart';
import 'backup.dart';
import 'common_widgets.dart';
import 'household_actions.dart';
import 'household_cards.dart';
import 'language.dart';
import 'language_view.dart';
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
  final _saveButton = GlobalKey<SaveButtonState>();

  Future<void> _addPerson() async {
    final name = _inviteNameCtrl.text.trim();
    final email = _inviteEmailCtrl.text.trim().toLowerCase();
    if (name.isEmpty || (AppConfig.isShared && !email.contains('@'))) {
      _tell(AppConfig.isShared
          ? tr('Ingresa el nombre y un correo electrónico válido.')
          : tr('Ingresa el nombre.'));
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
    if (mounted) _tell(tr('Enlace copiado. Envíaselo a {}; vence en 7 días.', [name]));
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
                            ? tr('Modo Familiar Activo ({} personas compartiendo)', [members.length])
                            : tr('Modo Personal Activo (1 sola persona registrada)'),
                        style: const TextStyle(
                            fontSize: 16, fontWeight: FontWeight.bold),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  isFamily
                      ? tr('Los gastos de todas las personas se suman y se calcula cuánto corresponde a cada una.')
                      : tr('Pasa automáticamente a Modo Familiar cuando hay más de una persona. Entonces verás los gastos de cada una y el reparto.'),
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
                              ? tr('Invitar a tu hogar')
                              : tr('Agregar una persona'),
                          style: const TextStyle(
                              fontSize: 17, fontWeight: FontWeight.bold)),
                    ),
                    Chip(
                      visualDensity: VisualDensity.compact,
                      label: Text(
                        tr('{} de {}', [members.length, maxHouseholdMembers]),
                        style: const TextStyle(
                            fontWeight: FontWeight.bold, fontSize: 12),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _inviteNameCtrl,
                  textInputAction: AppConfig.isShared
                      ? TextInputAction.next
                      : TextInputAction.done,
                  onSubmitted: AppConfig.isShared
                      ? null
                      : (_) => _saveButton.currentState?.press(),
                  decoration: InputDecoration(
                    labelText: tr('Nombre del Familiar'),
                    prefixIcon: const Icon(Icons.badge_outlined),
                    isDense: true,
                  ),
                ),
                if (AppConfig.isShared) ...[
                const SizedBox(height: 10),
                TextField(
                  controller: _inviteEmailCtrl,
                  keyboardType: TextInputType.emailAddress,
                  textInputAction: TextInputAction.done,
                  onSubmitted: (_) => _saveButton.currentState?.press(),
                  decoration: InputDecoration(
                    labelText: tr('Correo Electrónico del Familiar'),
                    prefixIcon: const Icon(Icons.mail_outline),
                    isDense: true,
                  ),
                ),
                ] else
                  Padding(
                    padding: EdgeInsets.only(top: 8),
                    child: Text(
                        tr('Sirve para anotar quién hizo cada gasto en este dispositivo.'),
                        style: TextStyle(fontSize: 12, color: context.scheme.onSurfaceVariant)),
                  ),
                const SizedBox(height: 14),
                SaveButton(
                  key: _saveButton,
                  onPressed: _addPerson,
                  label: AppConfig.isShared ? tr('Crear invitación') : tr('Agregar'),
                ),
              ],
            ),
          ),
        ),

        // Sin servidor solo se agregan nombres. Quien busca cómo invitar debe saber por qué no puede.
        if (!AppConfig.isShared)
          Card(
            margin: const EdgeInsets.only(top: 12),
            child: ListTile(
              leading: const Icon(Icons.group_add_outlined),
              title: Text(tr('Invitar a tu hogar'),
                  style: const TextStyle(fontWeight: FontWeight.bold)),
              subtitle: Text(tr(
                  'Todavía no se puede: {} guarda tus datos solo en este dispositivo. Más adelante podrás enviar desde aquí un enlace, y cada persona entrará desde su teléfono con su propia cuenta.',
                  [appName])),
            ),
          ),

        if (pendingInvites.isNotEmpty) ...[
          const SizedBox(height: 16),
          Text(tr('Invitaciones Pendientes de Aceptación'),
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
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
                          Text(tr('Todavía no se une'),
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
                            label: Text(tr('Copiar enlace')),
                          ),
                          TextButton(
                            onPressed: () => runAction(
                                context,
                                () => ref.read(householdActionsProvider)
                                    .cancelInvitation(inv)),
                            child: Text(tr('Cancelar')),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              )),
        ],
        const SizedBox(height: 18),

        Text(tr('Integrantes Activos en la Cuenta'),
            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
        const SizedBox(height: 8),
        ...members.map((m) {
          final memberSpent = spent[m.id] ?? 0;
          return Card(
            margin: const EdgeInsets.only(bottom: 8),
            child: ItemTile(
              leading: CircleAvatar(child: Text(initialOf(m.name))),
              title: Text(m.name,
                  style: const TextStyle(fontWeight: FontWeight.bold)),
              subtitle: Text(
                  tr('{}Gastos registrados: {}', [m.email.isEmpty ? '' : '${m.email} • ', currency.format(memberSpent)])),
              trailing: m.isOwner
                  ? Chip(label: Text(tr('Titular')))
                  : MemberMenu(member: m),
            ),
          );
        }),

        const SplitCard(),
        if (AppConfig.isShared && !isFamily) const JoinHouseholdCard(),
        const BackupCard(),
        const MyAccountCard(),
        const LanguageCard(),
        const AndroidAppCard(),
      ],
    );
  }
}
