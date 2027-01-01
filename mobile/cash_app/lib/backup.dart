import 'dart:convert';

import 'package:cryptography/dart.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import 'account_dialogs.dart';
import 'api_client.dart';
import 'app_name.dart';
import 'browser.dart' if (dart.library.js_interop) 'browser_web.dart';
import 'chores.dart';
import 'files.dart';
import 'household_actions.dart';
import 'language.dart';
import 'models.dart';
import 'pantry.dart';
import 'providers.dart';
import 'shopping.dart';
import 'storage.dart';
import 'upkeep.dart';

// ============================================================================
// COPIA DE SEGURIDAD
// ============================================================================
/// Todo lo anotado, en un archivo de texto. No lleva contraseñas ni códigos de recuperación.
class Backup {
  /// No cambia con el nombre de la app: así se abren las copias anteriores.
  static const _app = 'cash';

  /// Las versiones del archivo. Una app anterior a los hogares compartidos pide actualizarse para abrir la segunda.
  static const _ofDevice = 1, _ofHousehold = 2;
  static const _parts = [
    'accounts', 'categories', 'tx', 'installments', 'goals', 'bills', //
    'members', 'children', 'shopping', 'sri', 'pantry',
    'upkeep'
  ];

  final DateTime savedAt;

  /// De un hogar compartido, como el servidor la da y la recibe. Si no, es lo que guardó un dispositivo.
  final bool isShared;
  final Map<String, List<dynamic>> _data;
  const Backup._(this.savedAt, this._data, {this.isShared = false});

  static String _key(String email, String part) =>
      'cash_u_${email.toLowerCase().trim()}_$part';

  factory Backup.of(String email, DateTime now) => Backup._(now, {
        for (final part in _parts)
          if (globalPrefs.getString(_key(email, part)) case final raw?)
            part: jsonDecode(raw)
      });

  /// Una huella de lo que guarda este dispositivo. Cambia cuando cambia algo.
  static String fingerprint(String email) {
    final contents = [
      for (final part in _parts) globalPrefs.getString(_key(email, part)) ?? ''
    ].join('\n');
    return base64Encode(
        const DartSha256().hashSync(utf8.encode(contents)).bytes);
  }

  /// Con lo que respondió el servidor.
  factory Backup.shared(Map<String, dynamic> household, DateTime now) =>
      Backup._(now, _lists(household), isShared: true);

  static Map<String, List<dynamic>> _lists(Map<String, dynamic> data) => {
        for (final MapEntry(:key, :value) in data.entries)
          if (value is List) key: value
      };

  /// Lanza [CashActionException] si el texto no es una copia de esta app.
  factory Backup.parse(String text) {
    try {
      final json = jsonDecode(text) as Map<String, dynamic>;
      if (json['app'] == _app && json['version'] > _ofHousehold) {
        throw CashActionException(
            tr('La copia es de una versión más nueva de {}. Actualiza la app y vuelve a intentarlo.', [appName]));
      }
      if (json['app'] == _app) {
        return Backup._(
            DateTime.parse(json['savedAt']).toLocal(), _lists(json['data']),
            isShared: json['version'] == _ofHousehold);
      }
    } on CashActionException {
      rethrow;
    } catch (_) {
      // No es JSON, o le faltan partes.
    }
    throw CashActionException(
        tr('Ese archivo no es una copia de seguridad de {}.', [appName]));
  }

  String get text => jsonEncode({
        'app': _app,
        'version': isShared ? _ofHousehold : _ofDevice,
        'savedAt': savedAt.toUtc().toIso8601String(),
        'data': _data,
      });

  int get movements => _data[isShared ? 'movements' : 'tx']?.length ?? 0;

  /// Lo que la persona eligió para el SRI. El servidor no lo guarda.
  List<dynamic> get sri => _data['sri'] ?? const [];

  /// Como la recibe el servidor. Quien era titular en un dispositivo pasa a ser [user].
  Future<Map<String, dynamic>> forServer(RegisteredUser user) async {
    if (isShared) return {..._data}..remove('sri');
    // Pasa un momento por este dispositivo, para leerla igual que lo guardado en él por cualquier versión.
    const nobody = 'copia';
    await restore(RegisteredUser(
        id: user.id, fullName: user.fullName, email: nobody, passwordHash: '', role: user.role));
    try {
      return deviceData(nobody);
    } finally {
      for (final part in _parts) {
        await globalPrefs.remove(_key(nobody, part));
      }
    }
  }

  /// Reemplaza todo lo que [user] tiene en este dispositivo. Si algo falla, deja lo que había.
  Future<void> restore(RegisteredUser user) async {
    if (isShared) {
      throw CashActionException(
          tr('Esa copia es de un hogar compartido, y esta versión de {} guarda los datos solo en este dispositivo.', [appName]));
    }
    final before = {
      for (final part in _parts)
        part: globalPrefs.getString(_key(user.email, part))
    };
    try {
      if (!_data.containsKey('accounts') || !_data.containsKey('categories')) {
        throw const FormatException('Faltan las cuentas o las categorías');
      }
      final members = _data['members'] ?? const [];
      final owner =
          members.where((m) => m['isOwner'] == true).firstOrNull?['name'];
      // La cuenta de este dispositivo puede tener otro nombre u otro correo.
      final data = {
        ..._data,
        'members': [
          for (final m in members)
            m['isOwner'] == true
                ? {
                    ...m,
                    'id': user.id,
                    'name': user.fullName,
                    'email': user.email
                  }
                : m
        ],
        'tx': [
          for (final t in _data['tx'] ?? const [])
            owner != null && t['memberName'] == owner
                ? {...t, 'memberName': user.fullName}
                : t
        ],
      };
      for (final part in _parts) {
        final saved = await globalPrefs.setString(
            _key(user.email, part), jsonEncode(data[part] ?? const []));
        if (!saved) throw StateError('No hay espacio');
      }
      _readAll(user.email);
    } catch (_) {
      // Primero se libera el espacio, para que lo anterior vuelva a caber.
      for (final part in _parts) {
        await globalPrefs.remove(_key(user.email, part));
      }
      for (final MapEntry(:key, :value) in before.entries) {
        if (value != null) {
          await globalPrefs.setString(_key(user.email, key), value);
        }
      }
      throw CashActionException(
          tr('No se pudo restaurar la copia. Tus datos siguen como estaban.'));
    }
  }

  /// Falla si alguna parte no se puede leer.
  static void _readAll(String email) {
    CashStorageEngine.getAccounts(email);
    CashStorageEngine.getCategories(email);
    CashStorageEngine.getTransactions(email);
    CashStorageEngine.getInstallments(email);
    CashStorageEngine.getGoals(email);
    CashStorageEngine.getBills(email);
    CashStorageEngine.getMembers(email);
    LocalChores(email).profiles();
    LocalShopping(email).list();
    LocalPantry(email).list();
    LocalUpkeep(email).list();
  }
}

final _day = DateFormat('dd/MM/yyyy');

/// La última copia que se guardó desde este dispositivo, y cuándo se dejó la siguiente para después.
class LastBackup {
  final DateTime? saved, postponed;

  /// [Backup.fingerprint] de ese momento.
  final String? fingerprint;
  const LastBackup({this.saved, this.fingerprint, this.postponed});
}

final lastBackupProvider =
    NotifierProvider<LastBackupNotifier, LastBackup>(LastBackupNotifier.new);

class LastBackupNotifier extends Notifier<LastBackup> {
  static const _saved = 'backup_saved',
      _fingerprint = 'backup_fingerprint',
      _postponed = 'backup_postponed';

  @override
  LastBackup build() {
    final email = ref.watch(authSessionProvider)?.email;
    if (email == null) return const LastBackup();
    String? read(String part) => globalPrefs.getString(Backup._key(email, part));
    return LastBackup(
        saved: DateTime.tryParse(read(_saved) ?? ''),
        fingerprint: read(_fingerprint),
        postponed: DateTime.tryParse(read(_postponed) ?? ''));
  }

  /// Lo que hay ahora está en una copia de [when].
  Future<void> save(DateTime when) => _write((email) => {
        _saved: when.toIso8601String(),
        _fingerprint: Backup.fingerprint(email)
      });

  Future<void> postpone() => _write(
      (_) => {_postponed: ref.read(clockProvider)().toIso8601String()});

  Future<void> _write(Map<String, String> Function(String email) values) async {
    final email = ref.read(authSessionProvider)?.email;
    if (email == null) return;
    for (final MapEntry(:key, :value) in values(email).entries) {
      await globalPrefs.setString(Backup._key(email, key), value);
    }
    ref.invalidateSelf();
  }
}

/// Un navegador de iPhone o iPad puede borrar lo que guarda una página si pasan siete días de uso sin abrirla. A una
/// app de la pantalla de inicio no le pasa: https://webkit.org/blog/10218/full-third-party-cookie-blocking-and-more/
final browserForgetsProvider = Provider<bool>((_) =>
    kIsWeb &&
    defaultTargetPlatform == TargetPlatform.iOS &&
    isInBrowserTab &&
    !AppConfig.isShared);

String get _browserForgets =>
    tr('Este navegador puede borrar tus datos si pasas siete días sin abrir la página. Desde la pantalla de inicio no los borra.');

String get _addToHomeScreen =>
    tr('Toca Compartir, que puede estar dentro de "···", y elige "Agregar a Inicio".');

/// Antes de crear una cuenta en un navegador que puede borrarla.
class HomeScreenNote extends StatelessWidget {
  const HomeScreenNote({super.key});

  @override
  Widget build(BuildContext context) => Card(
        margin: const EdgeInsets.fromLTRB(4, 0, 4, 16),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(tr('Primero, agrega {} a tu pantalla de inicio', [appName]),
                  style: const TextStyle(fontWeight: FontWeight.bold)),
              const SizedBox(height: 6),
              Text(_browserForgets),
              const SizedBox(height: 6),
              Text('$_addToHomeScreen ${tr('Luego abre {} desde ahí.', [appName])}'),
            ],
          ),
        ),
      );
}

/// Si toca recordar la copia: la última es de hace 30 días o más y algo cambió desde entonces, o no hay ninguna y lo
/// anotado ya tiene ese tiempo.
bool needsBackup(LastBackup last, DateTime today, List<TxItem> movements,
    String Function() fingerprint) {
  bool isRecent(DateTime? date) => _isWithin(30, date, today);
  if (movements.isEmpty || isRecent(last.postponed) || isRecent(last.saved)) {
    return false;
  }
  return last.saved == null
      ? movements.any((m) => !isRecent(m.date))
      : last.fingerprint != fingerprint();
}

bool _isWithin(int days, DateTime? date, DateTime today) =>
    date != null &&
    date.isAfter(DateTime(today.year, today.month, today.day - days));

/// [button] es el que se tocó.
Future<void> saveBackup(BuildContext button, WidgetRef ref) {
  final last = ref.read(lastBackupProvider.notifier);
  final saveFile = ref.read(saveTextFileProvider);
  return runAction(button, () async {
    final copy = await ref.read(householdActionsProvider).backup();
    if (!button.mounted) return;
    final day = DateFormat('yyyy-MM-dd').format(copy.savedAt);
    final saved = await saveFile(button, '${appName.toLowerCase()}-$day.json',
        copy.text, 'application/json');
    if (saved) await last.save(copy.savedAt);
  });
}

/// En Hoy, cuando los datos están solo en este dispositivo y hace tiempo que no se copian, o el navegador puede borrarlos.
class BackupReminder extends ConsumerWidget {
  const BackupReminder({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(authSessionProvider);
    if (AppConfig.isShared || user == null) return const SizedBox.shrink();
    final last = ref.watch(lastBackupProvider);
    final today = ref.watch(todayProvider);
    final movements = ref.watch(transactionsListProvider);
    final browserForgets = ref.watch(browserForgetsProvider);
    final isDue = browserForgets
        ? movements.isNotEmpty && !_isWithin(7, last.postponed, today)
        : needsBackup(last, today, movements,
            () => Backup.fingerprint(user.email));
    if (!isDue) return const SizedBox.shrink();
    return Card(
      margin: const EdgeInsets.only(top: 16),
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
                browserForgets
                    ? tr('Pasa {} a tu pantalla de inicio', [appName])
                    : tr('Guarda una copia de tus datos'),
                style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
            for (final line in browserForgets
                ? [
                    _browserForgets,
                    tr('1. Guarda aquí una copia.'),
                    '2. $_addToHomeScreen',
                    tr('3. Abre {} desde ahí, crea tu cuenta y toca "Restaurar una copia".', [appName]),
                  ]
                : [
                    last.saved == null
                        ? tr('Están solo en este dispositivo, y todavía no has guardado ninguna copia.')
                        : tr('Están solo en este dispositivo. Tu última copia es del {}.', [_day.format(last.saved!)])
                  ]) ...[const SizedBox(height: 6), Text(line)],
            const SizedBox(height: 12),
            Builder(
              builder: (button) => SaveButton(
                  onPressed: () => saveBackup(button, ref),
                  label: tr('Guardar una copia')),
            ),
            const SizedBox(height: 6),
            TextButton(
                onPressed: ref.read(lastBackupProvider.notifier).postpone,
                child: Text(tr('Ahora no'))),
          ],
        ),
      ),
    );
  }
}

/// Si esta persona puede traer aquí una copia. En un hogar compartido, solo quien es titular y mientras esté vacío.
final canRestoreProvider = Provider<bool>((ref) =>
    !AppConfig.isShared ||
    ref.watch(canInviteProvider) && ref.watch(isHouseholdEmptyProvider));

class RestoreButton extends ConsumerWidget {
  const RestoreButton({super.key});

  Future<void> _restore(BuildContext context, WidgetRef ref) async {
    final file = await openFile(acceptedTypeGroups: [
      XTypeGroup(
        label: tr('Copia de {}', [appName]),
        extensions: const ['json'],
        // Algunos teléfonos no reconocen el tipo de un archivo descargado.
        mimeTypes: const ['application/json', 'text/plain', 'application/octet-stream'],
        uniformTypeIdentifiers: const ['public.json', 'public.plain-text'],
      )
    ]);
    if (file == null || !context.mounted) return;
    Backup? backup;
    final read = await runAction(
        context,
        () async => backup =
            Backup.parse(utf8.decode(await file.readAsBytes(), allowMalformed: true)));
    if (!read || !context.mounted) return;
    await restoreBackup(context, ref, backup!);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) => TextButton(
      onPressed: () => _restore(context, ref),
      child: Text(tr('Restaurar una copia')));
}

class BackupCard extends ConsumerWidget {
  const BackupCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lastSaved = ref.watch(lastBackupProvider).saved;
    return Card(
      margin: const EdgeInsets.only(top: 16),
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(tr('Copia de seguridad'),
                style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
            const SizedBox(height: 6),
            Text(AppConfig.isShared
                ? tr('Los datos del hogar están en el servidor. Guarda una copia de vez en cuando, por si se pierden. Cualquiera que abra el archivo puede leerlos, así que guárdalo en un lugar privado.')
                : tr('Tus datos están solo en este dispositivo. Guarda una copia para no perderlos, o para pasarlos a otro. Cualquiera que abra el archivo puede leerlos, así que guárdalo en un lugar privado.')),
            if (lastSaved != null) ...[
              const SizedBox(height: 6),
              Text(tr('Última copia: {}', [_day.format(lastSaved)]),
                  style: const TextStyle(fontWeight: FontWeight.w600)),
            ],
            const SizedBox(height: 12),
            Builder(
              builder: (button) => SaveButton(
                  onPressed: () => saveBackup(button, ref),
                  label: tr('Guardar una copia')),
            ),
            const SizedBox(height: 6),
            ref.watch(canRestoreProvider)
                ? const RestoreButton()
                : Text(
                    tr('Una copia se restaura en un hogar vacío, y lo hace quien es titular.'),
                    style: const TextStyle(fontSize: 12)),
          ],
        ),
      ),
    );
  }
}

/// Pregunta antes de reemplazar los datos, y muestra los restaurados.
Future<void> restoreBackup(
    BuildContext context, WidgetRef ref, Backup backup) async {
  final user = ref.read(authSessionProvider);
  if (user == null) return;
  final count = backup.movements == 1
      ? tr('1 movimiento')
      : tr('{} movimientos', [backup.movements]);
  final String effect;
  if (AppConfig.isShared) {
    effect =
        tr(' Pasa todo a tu hogar, menos las demás personas y los dispositivos vinculados.');
  } else {
    effect = CashStorageEngine.hasData(user.email)
        ? tr(' Reemplaza todo lo que tienes ahora en este dispositivo.')
        : '';
  }
  final sure = await confirmAction(context,
      title: tr('Restaurar la copia'),
      message:
          tr('La copia es del {} y tiene {}.{}', [_day.format(backup.savedAt), count, effect]),
      action: tr('Restaurar'));
  if (!sure || !context.mounted) return;
  // El botón puede desaparecer cuando ya hay datos.
  final last = ref.read(lastBackupProvider.notifier);
  final messenger = ScaffoldMessenger.of(context);
  final restored = await runAction(
      context, () => ref.read(householdActionsProvider).restore(backup));
  if (!restored) return;
  await last.save(backup.savedAt);
  messenger.showSnackBar(SnackBar(content: Text(tr('Copia restaurada.'))));
}
