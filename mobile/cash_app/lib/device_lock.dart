import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'chores.dart';

class LockableApp {
  final String id;
  final String name;
  const LockableApp(this.id, this.name);
}

class LockStatus {
  /// Hay un PIN: una persona adulta activó el bloqueo.
  final bool isConfigured;

  /// Android permite que Cash bloquee. Sin esto, el bloqueo no funciona.
  final bool hasPermission;
  final Set<String> allowedApps;
  const LockStatus(this.isConfigured, this.hasPermission, this.allowedApps);
  bool get isActive => isConfigured && hasPermission;
}

/// Bloquea las demás apps de este dispositivo mientras no se estén usando los minutos. La parte nativa está en android_lock/.
class DeviceLock {
  static const _channel = MethodChannel('cash/device_lock');

  static bool get isSupported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  static Future<LockStatus> status() async {
    final j = (await _channel.invokeMapMethod<String, dynamic>('status'))!;
    return LockStatus(j['configured'], j['permission'],
        (j['allowed'] as List).cast<String>().toSet());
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
  static Future<String?> checkPin(String pin) =>
      _channel.invokeMethod<String>('checkPin', {'pin': pin});
  static Future<void> setAllowed(Set<String> apps) =>
      _channel.invokeMethod('setAllowed', {'apps': apps.toList()});

  /// Termina el rato que da el PIN para usar los ajustes.
  static Future<void> lockNow() => _channel.invokeMethod('lockNow');
  static Future<void> turnOff() => _channel.invokeMethod('turnOff');

  /// Hasta cuándo se pueden usar las demás apps. El bloqueo llega a esa hora aunque Cash esté cerrada o sin conexión.
  /// Con [url] y [token], pregunta además al servidor si una persona adulta paró el tiempo.
  static Future<void> sync(ChildProfile child, {String? url, String? token}) async {
    if (!isSupported) return;
    await _channel.invokeMethod('setEndsAt', {
      'millis': child.timerEndsAt?.millisecondsSinceEpoch ?? 0,
      'url': url,
      'token': token,
    });
  }
}
