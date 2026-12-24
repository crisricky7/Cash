import 'dart:convert';

import 'package:dio/dio.dart';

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

  Future<void> save() => globalPrefs.setString(
      _key, jsonEncode({'token': token, 'user': user.toJson()}));

  static Future<void> clear() => globalPrefs.remove(_key);
}

class ApiClient {
  final Dio _dio;
  final String? Function() _token;

  ApiClient({required String baseUrl, String? Function()? token})
      : _token = token ?? (() => ApiSession.load()?.token),
        _dio = Dio(BaseOptions(
          baseUrl: baseUrl,
          // Un servidor gratuito puede tardar cerca de un minuto en despertar.
          connectTimeout: const Duration(seconds: 90),
          receiveTimeout: const Duration(seconds: 90),
        ));

  Future<dynamic> get(String path) => _send('GET', path);
  Future<dynamic> post(String path, Map<String, dynamic> body) =>
      _send('POST', path, body);
  Future<dynamic> put(String path, Map<String, dynamic> body) =>
      _send('PUT', path, body);
  Future<dynamic> delete(String path) => _send('DELETE', path);

  Future<dynamic> _send(String method, String path,
      [Map<String, dynamic>? body]) async {
    final token = _token();
    try {
      final response = await _dio.request<dynamic>(
        path,
        data: body,
        options: Options(
          method: method,
          headers: {if (token != null) 'Authorization': 'Bearer $token'},
        ),
      );
      return response.data;
    } on DioException catch (e) {
      throw _describe(e, method, signedIn: token != null);
    }
  }

  static CashActionException _describe(DioException e, String method,
      {required bool signedIn}) {
    final status = e.response?.statusCode;
    if (status == null) {
      return CashActionException(
          method == 'GET'
              ? 'No hay conexión con el servidor.'
              : 'No hay conexión con el servidor. Revisa si el cambio se guardó antes de repetirlo.',
          noConnection: true);
    }
    if (status == 401 && signedIn) {
      return const CashActionException('Tu sesión venció. Vuelve a entrar.',
          sessionExpired: true);
    }
    if (status == 429) {
      return const CashActionException(
          'Demasiados intentos. Espera un minuto y vuelve a probar.');
    }
    final data = e.response?.data;
    final detail = data is Map ? data['detail'] : null;
    return CashActionException(detail is String && status < 500
        ? detail
        : 'El servidor no pudo completar la acción.',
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
