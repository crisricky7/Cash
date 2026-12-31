import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'api_client.dart';
import 'household_actions.dart';
import 'language.dart';
import 'models.dart';
import 'providers.dart';
import 'storage.dart';

Future<bool> confirmAction(BuildContext context,
        {required String title,
        required String message,
        required String action}) async =>
    await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        scrollable: true,
        content: Text(message),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(tr('Cancelar'))),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true), child: Text(action)),
        ],
      ),
    ) ??
    false;

/// El código se ve una sola vez, así que solo se cierra con el botón.
Future<void> showRecoveryCode(BuildContext context, String code,
        {String? forPerson}) =>
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => PopScope(
        canPop: false,
        child: AlertDialog(
          title: Text(forPerson == null
              ? tr('Guarda tu código de recuperación')
              : tr('Código para {}', [forPerson])),
          scrollable: true,
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(forPerson == null
                  ? tr('Es la forma de volver a entrar si olvidas tu contraseña. Anótalo fuera de este dispositivo: no se vuelve a mostrar.')
                  : tr('Entrégaselo solo a {}. Sirve para poner una contraseña nueva en "¿Olvidaste tu contraseña?". Su código anterior ya no funciona.', [forPerson])),
              const SizedBox(height: 16),
              Center(
                child: SelectableText(code,
                    style: const TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                        fontFamily: 'monospace')),
              ),
            ],
          ),
          actions: [
            TextButton.icon(
              onPressed: () => Clipboard.setData(ClipboardData(text: code)),
              icon: const Icon(Icons.copy, size: 18),
              label: Text(tr('Copiar')),
            ),
            FilledButton(
                onPressed: () => Navigator.pop(ctx),
                child: Text(tr('Ya lo guardé'))),
          ],
        ),
      ),
    );

/// Pide la contraseña y ejecuta [action] con ella. Devuelve si se completó.
Future<bool> askPassword(BuildContext context,
        {required String title,
        required String message,
        required String button,
        required Future<void> Function(String password) action}) async =>
    await showDialog<bool>(
      context: context,
      builder: (_) => _PasswordDialog(
          title: title, message: message, button: button, action: action),
    ) ??
    false;

class _PasswordDialog extends StatefulWidget {
  final String title, message, button;
  final Future<void> Function(String password) action;
  const _PasswordDialog(
      {required this.title,
      required this.message,
      required this.button,
      required this.action});
  @override
  State<_PasswordDialog> createState() => _PasswordDialogState();
}

class _PasswordDialogState extends State<_PasswordDialog> {
  final _passwordCtrl = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _passwordCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    try {
      await widget.action(_passwordCtrl.text);
      if (mounted) Navigator.pop(context, true);
    } on CashActionException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(widget.title),
        scrollable: true,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(widget.message),
            const SizedBox(height: 14),
            TextField(
              controller: _passwordCtrl,
              obscureText: true,
              decoration: InputDecoration(
                  labelText: tr('Contraseña'),
                  errorText: _error,
                  errorMaxLines: 3),
            ),
          ],
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(tr('Cancelar'))),
          SaveButton(
              onPressed: _submit,
              label: widget.button,
              busyLabel: tr('Un momento...')),
        ],
      );
}

/// Qué se puede hacer con una persona del hogar que no es titular.
class MemberMenu extends ConsumerWidget {
  final HouseholdMember member;
  const MemberMenu({super.key, required this.member});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final actions = ref.read(householdActionsProvider);
    final isMe = member.id == ref.watch(authSessionProvider)?.id;
    final isOwner = ref.watch(canInviteProvider);

    Future<void> remove() async {
      final sure = await confirmAction(context,
          title: tr('Quitar a {}', [member.name]),
          message: AppConfig.isShared
              ? tr('Dejará de ver este hogar. Sus movimientos se quedan aquí. Conserva su cuenta, con un hogar propio y vacío.')
              : tr('Sus movimientos se quedan.'),
          action: tr('Quitar'));
      if (sure && context.mounted) {
        await runAction(context, () => actions.removeMember(member));
      }
    }

    Future<void> leave() async {
      final sure = await confirmAction(context,
          title: tr('Salir del hogar'),
          message:
              tr('Dejarás de ver estos datos y tendrás un hogar propio y vacío. Tus movimientos se quedan aquí. Para volver necesitas otra invitación.'),
          action: tr('Salir'));
      if (sure && context.mounted) {
        await runAction(context, actions.leaveHousehold);
      }
    }

    Future<void> help() async {
      String? code;
      final done = await runAction(
          context, () async => code = await actions.recoveryCodeFor(member));
      if (done && context.mounted) {
        await showRecoveryCode(context, code!, forPerson: member.name);
      }
    }

    Future<void> makeOwner() => askPassword(
          context,
          title: tr('Hacer titular a {}', [member.name]),
          message:
              tr('{} podrá invitar y quitar personas, también a ti, y crear códigos para que alguien recupere su contraseña. Tú dejarás de poder hacerlo, y solo {} podrá devolverte la titularidad.', [member.name, member.name]),
          button: tr('Hacer titular'),
          action: (password) => actions.makeOwner(member, password),
        );

    final options = [
      if (isMe && AppConfig.isShared) (tr('Salir del hogar'), leave),
      if (!isMe && isOwner) (tr('Quitar del hogar'), remove),
      if (!isMe && isOwner && AppConfig.isShared)
        (tr('Olvidó su contraseña'), help),
      if (!isMe && isOwner && AppConfig.isShared)
        (tr('Hacer titular'), makeOwner),
    ];
    if (options.isEmpty) return const SizedBox.shrink();
    return PopupMenuButton<Future<void> Function()>(
      tooltip: tr('Opciones de {}', [member.name]),
      onSelected: (action) => action(),
      itemBuilder: (_) => [
        for (final (label, action) in options)
          PopupMenuItem(value: action, child: Text(label))
      ],
    );
  }
}

/// Para quien ya tiene cuenta y recibe una invitación.
class JoinHouseholdCard extends ConsumerStatefulWidget {
  const JoinHouseholdCard({super.key});
  @override
  ConsumerState<JoinHouseholdCard> createState() => _JoinHouseholdCardState();
}

class _JoinHouseholdCardState extends ConsumerState<JoinHouseholdCard> {
  final _inviteCtrl =
      TextEditingController(text: Uri.base.queryParameters['invite'] ?? '');

  @override
  void dispose() {
    _inviteCtrl.dispose();
    super.dispose();
  }

  Future<void> _join() async {
    final token = invitationTokenFrom(_inviteCtrl.text);
    if (token == null) return;
    await runAction(context,
        () => ref.read(householdActionsProvider).joinHousehold(token));
  }

  @override
  Widget build(BuildContext context) => Card(
        margin: const EdgeInsets.only(top: 16),
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(tr('¿Te invitaron a otro hogar?'),
                  style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
              const SizedBox(height: 12),
              TextField(
                controller: _inviteCtrl,
                decoration: InputDecoration(
                  labelText: tr('Enlace o código de invitación'),
                  helperText: tr('Solo si tu hogar todavía no tiene datos.'),
                  prefixIcon: const Icon(Icons.group_add_outlined),
                ),
              ),
              const SizedBox(height: 14),
              SaveButton(onPressed: _join, label: tr('Unirme')),
            ],
          ),
        ),
      );
}

class MyAccountCard extends ConsumerWidget {
  const MyAccountCard({super.key});

  Future<void> _newCode(BuildContext context, WidgetRef ref) async {
    String? code;
    final done = await askPassword(
      context,
      title: tr('Crear otro código'),
      message: tr('El código anterior dejará de funcionar.'),
      button: tr('Crear código'),
      action: (password) async => code = await ref
          .read(householdActionsProvider)
          .newRecoveryCode(password),
    );
    if (done && context.mounted) await showRecoveryCode(context, code!);
  }

  Future<void> _delete(BuildContext context, WidgetRef ref) async {
    final hasOthers =
        AppConfig.isShared && ref.read(householdMembersProvider).length > 1;
    if (hasOthers && ref.read(canInviteProvider)) {
      await runAction(
          context,
          () => throw CashActionException(
              tr('Hay más personas en tu hogar. Primero elige "Hacer titular" en el menú de una de ellas.')));
      return;
    }
    final String effect;
    if (hasOthers) {
      effect =
          tr('Se borra tu cuenta. Lo que anotaste se queda en el hogar, con tu nombre. No se puede deshacer.');
    } else {
      effect =
          tr('Se borran tu cuenta y todo lo anotado{}. No se puede deshacer. Si quieres conservarlo, guarda antes una copia.', [AppConfig.isShared ? tr(' en tu hogar') : tr(' en este dispositivo')]);
    }
    final messenger = ScaffoldMessenger.of(context);
    final actions = ref.read(householdActionsProvider);
    final done = await askPassword(context,
        title: tr('Eliminar mi cuenta'),
        message: effect,
        button: tr('Eliminar'),
        action: actions.deleteOwnAccount);
    if (done) {
      messenger.showSnackBar(
          SnackBar(content: Text(tr('Tu cuenta se eliminó.'))));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) => Card(
        margin: const EdgeInsets.only(top: 16),
        child: Column(
          children: [
            ListTile(
              leading: const Icon(Icons.key_outlined),
              title: Text(tr('Mi código de recuperación'),
                  style: const TextStyle(fontWeight: FontWeight.bold)),
              subtitle: Text(tr('Crea otro si no guardaste el tuyo.')),
              onTap: () => _newCode(context, ref),
            ),
            ListTile(
              leading: const Icon(Icons.person_off_outlined),
              title: Text(tr('Eliminar mi cuenta'),
                  style: const TextStyle(fontWeight: FontWeight.bold)),
              subtitle: Text(tr('Borra tu cuenta y tus datos.')),
              onTap: () => _delete(context, ref),
            ),
          ],
        ),
      );
}

/// Ofrece pasar al servidor lo que se guardó antes en este dispositivo.
class DeviceDataCard extends ConsumerWidget {
  const DeviceDataCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!AppConfig.isShared ||
        !ref.watch(canInviteProvider) ||
        !ref.watch(isHouseholdEmptyProvider)) {
      return const SizedBox.shrink();
    }
    final users = CashStorageEngine.usersWithData();
    if (users.isEmpty) return const SizedBox.shrink();

    return Card(
      margin: const EdgeInsets.only(bottom: 16),
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(tr('Hay datos guardados en este dispositivo'),
                style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
            const SizedBox(height: 6),
            Text(
                tr('Puedes copiarlos a tu hogar mientras esté vacío. La copia de este dispositivo no se borra.')),
            const SizedBox(height: 12),
            for (final user in users)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: FilledButton.tonal(
                  onPressed: () => askPassword(
                    context,
                    title: tr('Pasar los datos de {}', [user.fullName]),
                    message:
                        tr('Escribe la contraseña que {} usaba en este dispositivo.', [user.email]),
                    button: tr('Pasar datos'),
                    action: (password) => ref
                        .read(householdActionsProvider)
                        .importFromDevice(user, password),
                  ),
                  child: Text(tr('Pasar los datos de {}', [user.email])),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
