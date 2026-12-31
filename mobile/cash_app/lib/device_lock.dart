import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'chores.dart';
import 'language.dart';

class LockableApp {
  final String id;
  final String name;
  const LockableApp(this.id, this.name);
}

class LockStatus {
  /// Hay un PIN: una persona adulta activó el bloqueo.
  final bool isConfigured;

  /// Android o iOS permiten que la app bloquee. Sin esto, el bloqueo no funciona.
  final bool hasPermission;
  final Set<String> allowedApps;

  /// iOS solo dice cuántas apps se permiten, no cuáles.
  final int allowedCount;
  const LockStatus(this.isConfigured, this.hasPermission, this.allowedApps,
      this.allowedCount);
  bool get isActive => isConfigured && hasPermission;
}

/// Bloquea las demás apps de este dispositivo mientras no se estén usando los minutos. La parte nativa está en android_lock/ y en ios_lock/.
class DeviceLock {
  static const _channel = MethodChannel('cash/device_lock');

  /// La app de Android para adultos no trae el bloqueo: tool/build_apks.sh explica por qué.
  static const _isIncluded =
      bool.fromEnvironment('CASH_DEVICE_LOCK', defaultValue: true);
  static bool get _isAndroid =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  static bool get isSupported => _isIncluded && (isApple || _isAndroid);

  /// Este Android puede bloquear, pero con la otra versión de la app.
  static bool get needsOtherVersion => !_isIncluded && _isAndroid;

  /// iPhone o iPad: el permiso, las apps y los ajustes los maneja iOS.
  static bool get isApple =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;

  static Future<LockStatus> status() async {
    final j = (await _channel.invokeMapMethod<String, dynamic>('status'))!;
    final allowed = (j['allowed'] as List).cast<String>().toSet();
    return LockStatus(j['configured'], j['permission'], allowed,
        j['allowedCount'] ?? allowed.length);
  }

  static Future<List<LockableApp>> apps() async => [
        for (final a in (await _channel.invokeListMethod<Map>('apps'))!)
          LockableApp(a['id'], a['name'])
      ]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));

  static Future<void> openPermission() =>
      _channel.invokeMethod('openPermission');
  static Future<void> openAppInfo() => _channel.invokeMethod('openAppInfo');
  static Future<void> setPin(String pin) =>
      _channel.invokeMethod('setPin', {'pin': pin});

  /// null si el PIN es correcto. Si no, el motivo.
  static Future<String?> checkPin(String pin) async {
    final reason =
        await _channel.invokeMethod<String>('checkPin', {'pin': pin});
    return reason == null ? null : trFilled(reason);
  }

  /// Por qué el dispositivo no pudo hacer algo, para mostrarlo.
  static String reason(PlatformException error) =>
      trFilled(error.message ?? error.code);

  /// Abre la lista de apps de iOS y termina cuando se cierra.
  static Future<void> chooseAllowed() => _channel.invokeMethod('chooseAllowed');
  static Future<void> setAllowed(Set<String> apps) =>
      _channel.invokeMethod('setAllowed', {'apps': apps.toList()});

  /// Termina el rato que da el PIN para usar los ajustes.
  static Future<void> lockNow() => _channel.invokeMethod('lockNow');
  static Future<void> turnOff() => _channel.invokeMethod('turnOff');

  /// Hasta cuándo se pueden usar las demás apps. El bloqueo llega a esa hora aunque la app esté cerrada o sin conexión.
  /// Con [url] y [token], Android pregunta además al servidor si una persona adulta paró el tiempo. iOS no deja preguntar con la app cerrada.
  static Future<void> sync(ChildProfile child, {String? url, String? token}) async {
    if (!isSupported) return;
    await _channel.invokeMethod('setEndsAt', {
      'millis': child.timerEndsAt?.millisecondsSinceEpoch ?? 0,
      'url': url,
      'token': token,
    });
  }
}
