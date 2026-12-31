import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'app_name.dart';
import 'device_lock.dart';
import 'household_actions.dart';
import 'language.dart';
import 'theme.dart';
import 'updates.dart';

/// Pide el PIN de la persona adulta. Devuelve si es correcto.
Future<bool> askPin(BuildContext context) async =>
    await showDialog<bool>(
        context: context, builder: (_) => const _PinDialog(isNew: false)) ??
    false;

class _PinDialog extends StatefulWidget {
  final bool isNew;
  const _PinDialog({required this.isNew});
  @override
  State<_PinDialog> createState() => _PinDialogState();
}

class _PinDialogState extends State<_PinDialog> {
  final _pinCtrl = TextEditingController();
  final _repeatCtrl = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _pinCtrl.dispose();
    _repeatCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final pin = _pinCtrl.text;
    String? error;
    if (!widget.isNew) {
      error = await DeviceLock.checkPin(pin);
    } else if (!RegExp(r'^\d{4,8}$').hasMatch(pin)) {
      error = tr('Usa de 4 a 8 números.');
    } else if (pin != _repeatCtrl.text) {
      error = tr('Los dos PIN no son iguales.');
    } else {
      await DeviceLock.setPin(pin);
    }
    if (!mounted) return;
    if (error == null) {
      Navigator.pop(context, true);
    } else {
      setState(() => _error = error);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(widget.isNew ? tr('Crea un PIN') : tr('PIN de la persona adulta')),
        scrollable: true,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (widget.isNew) ...[
              Text(DeviceLock.isApple
                  ? tr('Solo tú debes conocerlo. Sirve para cambiar o quitar el bloqueo en {}.', [appName])
                  : tr('Solo tú debes conocerlo. Sirve para abrir los ajustes de este dispositivo y para quitar el bloqueo.')),
              const SizedBox(height: 14),
            ],
            TextField(
              controller: _pinCtrl,
              obscureText: true,
              autofocus: true,
              keyboardType: TextInputType.number,
              decoration: InputDecoration(
                  labelText: 'PIN', errorText: _error, errorMaxLines: 3),
            ),
            if (widget.isNew) ...[
              const SizedBox(height: 12),
              TextField(
                controller: _repeatCtrl,
                obscureText: true,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(labelText: tr('Repite el PIN')),
              ),
            ],
          ],
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(tr('Cancelar'))),
          SaveButton(onPressed: _submit, label: tr('Continuar')),
        ],
      );
}

/// Dónde se descarga la versión con bloqueo, para abrirlo en este dispositivo o enviarlo a otro.
class LockDownload extends StatelessWidget {
  static const address = '$androidDownloads/casmy-ninos.apk';
  final String message;
  const LockDownload(this.message, {super.key});

  @override
  Widget build(BuildContext context) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(message),
          const SizedBox(height: 8),
          const SelectableText(address),
        ],
      );
}

/// Abre los ajustes del bloqueo, con el PIN si ya existe.
Future<void> openLockSettings(BuildContext context, String childName) async {
  if (DeviceLock.needsOtherVersion) {
    return showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('Bloqueo del dispositivo')),
        scrollable: true,
        content: LockDownload(
            tr('Esta versión de {} no bloquea las demás apps. Descarga la versión con bloqueo e instálala encima de esta, sin borrarla. Las tareas y los minutos se quedan.', [appName])),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: Text(tr('Cerrar'))),
          FilledButton(
              onPressed: () {
                Navigator.pop(ctx);
                openLink(context, LockDownload.address);
              },
              child: Text(tr('Descargar'))),
        ],
      ),
    );
  }
  final isConfigured = (await DeviceLock.status()).isConfigured;
  if (!context.mounted) return;
  if (isConfigured && !await askPin(context)) return;
  if (!context.mounted) return;
  await Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => DeviceLockSettings(childName: childName)));
  await DeviceLock.lockNow();
}

class DeviceLockSettings extends StatefulWidget {
  final String childName;
  const DeviceLockSettings({super.key, required this.childName});
  @override
  State<DeviceLockSettings> createState() => _DeviceLockSettingsState();
}

class _DeviceLockSettingsState extends State<DeviceLockSettings>
    with WidgetsBindingObserver {
  LockStatus? _status;
  List<LockableApp>? _apps;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  // Al volver de los ajustes de Android, el permiso pudo cambiar.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _load();
  }

  Future<void> _load() async {
    final status = await DeviceLock.status();
    final apps = DeviceLock.isApple ? null : _apps ?? await DeviceLock.apps();
    if (mounted) {
      setState(() {
        _status = status;
        _apps = apps;
      });
    }
  }

  Future<void> _turnOn() async {
    final configured = await showDialog<bool>(
        context: context, builder: (_) => const _PinDialog(isNew: true));
    if (configured ?? false) await _load();
  }

  Future<void> _turnOff() async {
    await DeviceLock.turnOff();
    await _load();
  }

  /// iOS pide el permiso en su propia ventana y puede negarlo.
  Future<void> _askApple(Future<void> Function() action) async {
    String? error;
    try {
      await action();
    } on PlatformException catch (e) {
      error = DeviceLock.reason(e);
    }
    if (mounted) setState(() => _error = error);
    await _load();
  }

  Future<void> _allow(String app, bool allowed) async {
    final next = {..._status!.allowedApps};
    allowed ? next.add(app) : next.remove(app);
    await DeviceLock.setAllowed(next);
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final status = _status;
    final bold = Theme.of(context).textTheme.titleMedium;
    return Scaffold(
      appBar: AppBar(title: Text(tr('Bloqueo del dispositivo'))),
      body: status == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Card(
                  child: ListTile(
                    leading: Icon(
                        status.isActive ? Icons.lock : Icons.lock_open,
                        color: status.isActive ? context.cashColors.done : context.cashColors.waiting),
                    title: Text(status.isActive
                        ? tr('Bloqueo activo')
                        : status.isConfigured
                            ? tr('Falta un permiso de {}', [DeviceLock.isApple ? 'Apple' : 'Android'])
                            : tr('Bloqueo apagado')),
                    subtitle: Text(
                        tr('Las demás apps solo se abren mientras {} usa sus minutos.', [widget.childName])),
                  ),
                ),
                const SizedBox(height: 16),
                if (!status.isConfigured) ...[
                  Text(tr('Qué hace {} con el permiso', [appName]), style: bold),
                  const SizedBox(height: 6),
                  Text(DeviceLock.isApple
                      ? tr('Para bloquear, {} usa Tiempo en Pantalla de Apple. iOS cierra las demás apps y no le dice a {} cuáles son ni cuáles se usan. También impide borrar apps y cambiar la hora de este dispositivo mientras el bloqueo esté activo.', [appName, appName])
                      : tr('Para bloquear, {} usa el servicio de accesibilidad de Android. Con él sabe qué app está abierta y muestra su pantalla de bloqueo encima. No lee lo que hay en la pantalla ni lo que se escribe, y no guarda ni envía a nadie qué apps se usan.', [appName])),
                  const SizedBox(height: 16),
                  FilledButton(
                      onPressed: _turnOn,
                      child: Text(tr('Aceptar y crear un PIN'))),
                ] else ...[
                  ...DeviceLock.isApple
                      ? _appleSettings(status, bold)
                      : _androidSettings(status, bold),
                  const SizedBox(height: 16),
                  OutlinedButton(
                      onPressed: _turnOff,
                      child: Text(tr('Apagar el bloqueo'))),
                ],
              ],
            ),
    );
  }

  List<Widget> _androidSettings(LockStatus status, TextStyle? bold) => [
        if (!status.hasPermission) ...[
          Text(tr('Activa el permiso'), style: bold),
          const SizedBox(height: 6),
          Text(
              tr('1. Toca "Abrir accesibilidad", elige la opción que empieza con "{}" y actívala.\n2. Si Android dice que el ajuste está restringido, toca "Información de la app", abre el menú de arriba, elige "Permitir ajustes restringidos" y repite el paso 1.', [appName])),
          const SizedBox(height: 10),
          FilledButton(
              onPressed: DeviceLock.openPermission,
              child: Text(tr('Abrir accesibilidad'))),
          TextButton(
              onPressed: DeviceLock.openAppInfo,
              child: Text(tr('Información de la app'))),
          const SizedBox(height: 16),
        ],
        Text(tr('Apps siempre permitidas'), style: bold),
        Text(
            tr('El teléfono y las llamadas de emergencia nunca se bloquean. Los ajustes piden tu PIN.')),
        for (final app in _apps ?? const <LockableApp>[])
          SwitchListTile(
            key: ValueKey(app.id),
            contentPadding: EdgeInsets.zero,
            title: Text(app.name),
            value: status.allowedApps.contains(app.id),
            onChanged: (on) => _allow(app.id, on),
          ),
      ];

  List<Widget> _appleSettings(LockStatus status, TextStyle? bold) => [
        if (!status.hasPermission) ...[
          Text(tr('Da el permiso'), style: bold),
          const SizedBox(height: 6),
          Text(
              tr('1. Este dispositivo debe usar la cuenta infantil de Apple de tu hijo o hija, dentro de tu grupo En familia.\n2. Toca "Dar permiso" y firma con tu propia cuenta de Apple cuando iOS lo pida.')),
          const SizedBox(height: 10),
          FilledButton(
              onPressed: () => _askApple(DeviceLock.openPermission),
              child: Text(tr('Dar permiso'))),
        ] else ...[
          Text(tr('Apps siempre permitidas'), style: bold),
          Text(switch (status.allowedCount) {
            0 => tr('Ninguna elegida.'),
            1 => tr('1 app elegida.'),
            final count => tr('{} apps elegidas.', [count]),
          }),
          Text(
              tr('El teléfono y las apps que marques en Ajustes > Tiempo en Pantalla > Siempre permitido nunca se bloquean.')),
          const SizedBox(height: 10),
          FilledButton(
              onPressed: () => _askApple(DeviceLock.chooseAllowed),
              child: Text(tr('Elegir apps'))),
        ],
        if (_error case final error?)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Text(error,
                style: TextStyle(color: Theme.of(context).colorScheme.error)),
          ),
      ];
}
