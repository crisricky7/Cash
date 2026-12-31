import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';

import 'host_answers.dart' if (dart.library.js_interop) 'host_answers_web.dart';
import 'language.dart';
import 'models.dart';
import 'storage.dart';

class AppConfig {
  /// Dirección de la API. Vacía, la app guarda todo en el dispositivo.
  static const apiUrl = String.fromEnvironment('CASH_API_URL');
  static const webUrl = String.fromEnvironment('CASH_WEB_URL',
      defaultValue: 'https://crisricky7.github.io/Cash/');
  static bool get isShared => apiUrl.isNotEmpty;
}

/// Un error que se puede mostrar tal cual a la persona.
class CashActionException implements Exception {
  final String message;
  final bool sessionExpired;

  /// La solicitud no tuvo respuesta. Puede que haya llegado al servidor o no.
  final bool noConnection;
  final bool notFound;
  const CashActionException(this.message,
      {this.sessionExpired = false, this.noConnection = false, this.notFound = false});
  @override
  String toString() => message;
}

class ApiSession {
  static const _key = 'cash_api_session_v1';
  static const _usedKey = 'cash_api_session_used_v1';
  final String token;
  final RegisteredUser user;

  /// Llega una sola vez, al crear la cuenta o cambiar la contraseña. No se guarda.
  final String? recoveryCode;
  const ApiSession(this.token, this.user, {this.recoveryCode});

  static ApiSession? load() {
    final raw = globalPrefs.getString(_key);
    if (raw == null) return null;
    final json = jsonDecode(raw) as Map<String, dynamic>;
    return ApiSession(json['token'], RegisteredUser.fromJson(json['user']));
  }

  /// Si en este dispositivo ya se entró alguna vez con una cuenta del servidor.
  static bool get wasUsed => globalPrefs.getBool(_usedKey) ?? false;

  Future<void> save() async {
    await globalPrefs.setString(
        _key, jsonEncode({'token': token, 'user': user.toJson()}));
    await globalPrefs.setBool(_usedKey, true);
  }

  static Future<void> clear() => globalPrefs.remove(_key);
}

/// Un servidor gratuito se apaga cuando nadie lo usa y tarda cerca de un minuto en despertar.
/// Mientras tanto su alojamiento retiene las solicitudes o responde un error por él.
class ApiClient {
  static const _wakeLimit = Duration(seconds: 90);
  static const _slowAfter = Duration(seconds: 4);

  final Dio _dio;
  final String? Function() _token;

  /// Avisa cuando hay solicitudes que esperan más de lo normal, y cuando dejan de esperar.
  final void Function(bool isSlow)? onSlow;
  int _slowRequests = 0;
  Future<Duration?>? _waking;

  ApiClient({required String baseUrl, String? Function()? token, this.onSlow})
      : _token = token ?? (() => ApiSession.load()?.token),
        _dio = Dio(BaseOptions(
          baseUrl: baseUrl,
          connectTimeout: _wakeLimit,
          receiveTimeout: _wakeLimit,
        ));

  Future<dynamic> get(String path) => _send('GET', path);
  Future<dynamic> post(String path, Map<String, dynamic> body) =>
      _send('POST', path, body);
  Future<dynamic> put(String path, Map<String, dynamic> body) =>
      _send('PUT', path, body);
  Future<dynamic> delete(String path) => _send('DELETE', path);

  Future<dynamic> _send(String method, String path,
      [Map<String, dynamic>? body]) async {
    var isSlow = false;
    final timer = Timer(_slowAfter, () {
      isSlow = true;
      if (++_slowRequests == 1) onSlow?.call(true);
    });
    final token = _token();
    Future<dynamic> request() async => (await _dio.request<dynamic>(
          path,
          data: body,
          options: Options(
            method: method,
            headers: {if (token != null) 'Authorization': 'Bearer $token'},
          ),
        ))
            .data;
    try {
      try {
        return await request();
      } on DioException catch (e) {
        final sinceFailure = Stopwatch()..start();
        if (!await _isAsleep(e)) rethrow;
        final uptime = await (_waking ??=
            _wake().whenComplete(() => _waking = null));
        // Si el servidor ya funcionaba cuando falló, pudo recibir el cambio. Repetirlo lo haría dos veces.
        if (uptime == null ||
            (method != 'GET' && uptime > sinceFailure.elapsed)) {
          rethrow;
        }
        return await request();
      }
    } on DioException catch (e) {
      throw _describe(e, method, signedIn: token != null);
    } finally {
      timer.cancel();
      if (isSlow && --_slowRequests == 0) onSlow?.call(false);
    }
  }

  /// Insiste hasta que el servidor responda. Devuelve cuánto lleva funcionando, o null si no despertó.
  Future<Duration?> _wake() async {
    final waited = Stopwatch()..start();
    while (waited.elapsed < _wakeLimit) {
      try {
        final answer = await _dio.get<dynamic>('/health/live');
        return Duration(milliseconds: answer.data['uptimeMs']);
      } on DioException catch (e) {
        if (!await _isAsleep(e)) return null;
        // Render solo lo despierta si le llegan varias solicitudes seguidas.
        await Future<void>.delayed(const Duration(seconds: 1));
      }
    }
    return null;
  }

  Future<bool> _isAsleep(DioException e) async =>
      _isFromHost(e.response) ||
      (e.type == DioExceptionType.connectionError &&
          await hostAnswers('${_dio.options.baseUrl}/health/live'));

  /// La API nunca responde estos errores: son del alojamiento, que contesta por ella.
  static bool _isFromHost(Response<dynamic>? response) =>
      (response?.statusCode ?? 0) > 500 ||
      (response?.headers.value('x-render-routing') ?? '')
          .startsWith('hibernate');

  static CashActionException _describe(DioException e, String method,
      {required bool signedIn}) {
    final status = e.response?.statusCode;
    if (status == null || _isFromHost(e.response)) {
      return CashActionException(
          method == 'GET'
              ? tr('No hay conexión con el servidor.')
              : tr('No hay conexión con el servidor. Revisa si el cambio se guardó antes de repetirlo.'),
          noConnection: true);
    }
    if (status == 401 && signedIn) {
      return CashActionException(tr('Tu sesión venció. Vuelve a entrar.'),
          sessionExpired: true);
    }
    if (status == 429) {
      return CashActionException(
          tr('Demasiados intentos. Espera un minuto y vuelve a probar.'));
    }
    final data = e.response?.data;
    final detail = data is Map ? data['detail'] : null;
    return CashActionException(detail is String && status < 500
        ? trFilled(detail)
        : tr('El servidor no pudo completar la acción.'),
        notFound: status == 404);
  }

  Future<ApiSession> login(String email, String password) async => sessionFrom(
      await post('/api/auth/login', {'email': email, 'password': password}));

  Future<ApiSession> register(String fullName, String email, String password,
          {String? invitationToken}) async =>
      sessionFrom(await post('/api/auth/register', {
        'fullName': fullName,
        'email': email,
        'password': password,
        'invitationToken': invitationToken,
      }));

  Future<ApiSession> resetPassword(
          String email, String code, String newPassword) async =>
      sessionFrom(await post('/api/auth/reset-password',
          {'email': email, 'recoveryCode': code, 'newPassword': newPassword}));

  static ApiSession sessionFrom(dynamic json) => ApiSession(
        json['token'],
        RegisteredUser(
          id: json['userId'],
          fullName: json['fullName'],
          email: json['email'],
          passwordHash: '',
          role: json['role'],
        ),
        recoveryCode: json['recoveryCode'],
      );
}

/// Acepta el código solo o el enlace completo de la invitación.
String? invitationTokenFrom(String text) {
  final value = text.trim();
  if (value.isEmpty) return null;
  return Uri.tryParse(value)?.queryParameters['invite'] ?? value;
}
