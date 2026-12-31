import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'account_dialogs.dart';
import 'api_client.dart';
import 'app_name.dart';
import 'chores_view.dart';
import 'common_widgets.dart';
import 'household_actions.dart';
import 'models.dart';
import 'providers.dart';
import 'storage.dart';
import 'theme.dart';

// ============================================================================
// PANTALLA DE REGISTRO E INICIO DE SESIÓN
// ============================================================================
class RealAuthScreen extends ConsumerStatefulWidget {
  const RealAuthScreen({super.key});
  @override
  ConsumerState<RealAuthScreen> createState() => _RealAuthScreenState();
}

class _RealAuthScreenState extends ConsumerState<RealAuthScreen> {
  bool _isRegisterMode = false;
  bool _isRecoverMode = false; // Cambiar una contraseña olvidada
  final _codeCtrl = TextEditingController();
  final _nameCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  final _passCtrl = TextEditingController();
  final _confirmPassCtrl = TextEditingController();
  final _inviteCtrl = TextEditingController();
  bool _submitting = false;
  String? _errorMsg;

  /// Quien usaba la app sin servidor no puede entrar con esa cuenta, y creería que perdió sus datos.
  late final bool _comesFromDevice = AppConfig.isShared &&
      !ApiSession.wasUsed &&
      CashStorageEngine.usersWithData().isNotEmpty;

  @override
  void initState() {
    super.initState();
    if (AppConfig.isShared) {
      final link = Uri.base.queryParameters;
      _inviteCtrl.text = link['invite'] ?? '';
      _emailCtrl.text = link['email'] ??
          (_comesFromDevice ? CashStorageEngine.getLastEmail() : null) ??
          '';
      _isRegisterMode = _inviteCtrl.text.isNotEmpty || _comesFromDevice;
      return;
    }
    final users = CashStorageEngine.getRegisteredUsers();
    if (users.isEmpty) {
      // Si aún no hay ningún usuario creado en el dispositivo, abre directo en "Crear Cuenta"
      _isRegisterMode = true;
    } else {
      final lastEmail = CashStorageEngine.getLastEmail();
      if (lastEmail != null) {
        _emailCtrl.text = lastEmail;
      }
    }
  }

  Future<void> _submitAuth() async {
    if (_submitting) return;
    setState(() => _submitting = true);
    try {
      await _authenticate();
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  Future<void> _authenticateOnServer(String email, String pass) async {
    if (_isRegisterMode && _nameCtrl.text.trim().isEmpty) {
      setState(() => _errorMsg = 'Ingresa tu nombre completo.');
      return;
    }
    final api = ref.read(apiClientProvider);
    try {
      final session = _isRecoverMode
          ? await api.resetPassword(email, _codeCtrl.text, pass)
          : _isRegisterMode
              ? await api.register(_nameCtrl.text.trim(), email, pass,
                  invitationToken: invitationTokenFrom(_inviteCtrl.text))
              : await api.login(email, pass);
      await session.save();
      if (session.recoveryCode != null && mounted) {
        await showRecoveryCode(context, session.recoveryCode!);
      }
      ref.read(authSessionProvider.notifier).state = session.user;
    } on CashActionException catch (e) {
      if (mounted) setState(() => _errorMsg = e.message);
    }
  }

  Future<void> _resetOnDevice(
      List<RegisteredUser> users, String email, String pass) async {
    final user = users.where((u) => u.email.toLowerCase() == email).firstOrNull;
    final hash = user?.recoveryCodeHash;
    if (user == null ||
        hash == null ||
        !await PasswordHasher.verify(
            RecoveryCode.normalize(_codeCtrl.text), hash)) {
      if (!mounted) return;
      setState(() => _errorMsg =
          'El correo o el código de recuperación no es correcto.');
      return;
    }
    final code = RecoveryCode.create();
    final updated = user.copyWith(
      passwordHash: await PasswordHasher.hash(pass),
      recoveryCodeHash: await PasswordHasher.hash(RecoveryCode.normalize(code)),
    );
    await CashStorageEngine.replaceUser(updated);
    await CashStorageEngine.setLastEmail(updated.email);
    if (mounted) await showRecoveryCode(context, code);
    ref.read(authSessionProvider.notifier).state = updated;
  }

  Future<void> _authenticate() async {
    setState(() => _errorMsg = null);
    final email = _emailCtrl.text.trim().toLowerCase();
    final pass = _passCtrl.text;

    if (email.isEmpty || !email.contains('@')) {
      setState(() => _errorMsg = 'Ingresa un correo electrónico válido.');
      return;
    }
    if (_isRegisterMode || _isRecoverMode) {
      if (pass.length < 8) {
        setState(() =>
            _errorMsg = 'La contraseña debe tener al menos 8 caracteres.');
        return;
      }
      if (pass != _confirmPassCtrl.text) {
        setState(() => _errorMsg = 'Las contraseñas no coinciden.');
        return;
      }
    }

    if (AppConfig.isShared) return _authenticateOnServer(email, pass);

    final users = CashStorageEngine.getRegisteredUsers();

    if (_isRecoverMode) return _resetOnDevice(users, email, pass);

    if (_isRegisterMode) {
      final fullName = _nameCtrl.text.trim();
      if (fullName.isEmpty) {
        setState(() => _errorMsg = 'Ingresa tu nombre completo.');
        return;
      }
      if (users.any((u) => u.email.toLowerCase() == email)) {
        setState(() =>
            _errorMsg = 'Este correo ya está registrado. Cambia a "Iniciar Sesión".');
        return;
      }

      final code = RecoveryCode.create();
      final newUser = RegisteredUser(
        id: DateTime.now().millisecondsSinceEpoch.toString(),
        fullName: fullName,
        email: email,
        passwordHash: await PasswordHasher.hash(pass),
        role: 'Usuario',
        recoveryCodeHash:
            await PasswordHasher.hash(RecoveryCode.normalize(code)),
      );

      final updatedUsers = [...users, newUser];
      await CashStorageEngine.saveRegisteredUsers(updatedUsers);
      await CashStorageEngine.initializeCleanWorkspaceForNewUser(newUser);
      await CashStorageEngine.setLastEmail(newUser.email);
      if (mounted) await showRecoveryCode(context, code);

      ref.read(authSessionProvider.notifier).state = newUser;
    } else {
      final match =
          users.where((u) => u.email.toLowerCase() == email).firstOrNull;
      if (match == null ||
          !await PasswordHasher.verify(pass, match.passwordHash)) {
        if (!mounted) return;
        setState(() =>
            _errorMsg = 'Correo o contraseña incorrectos. Si eres nuevo, pulsa "Crear Cuenta".');
        return;
      }
      await CashStorageEngine.initializeCleanWorkspaceForNewUser(match);
      await CashStorageEngine.setLastEmail(match.email);
      ref.read(authSessionProvider.notifier).state = match;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: Column(
                children: [
                  const CashLogo(size: 64),
                  const SizedBox(height: 12),
                  const Text(appName,
                      style: TextStyle(fontSize: 32, fontWeight: FontWeight.bold)),
                  Text(
                    'Control financiero personal y familiar',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: context.scheme.onSurfaceVariant, fontSize: 13),
                  ),
                  const SizedBox(height: 20),

                  // Selector: Iniciar Sesión vs Crear Cuenta Nueva
                  SegmentedButton<bool>(
                    segments: const [
                      ButtonSegment<bool>(
                        value: false,
                        icon: Icon(Icons.login, size: 18),
                        label: Text('Iniciar Sesión'),
                      ),
                      ButtonSegment<bool>(
                        value: true,
                        icon: Icon(Icons.person_add_alt_1, size: 18),
                        label: Text('Crear Cuenta'),
                      ),
                    ],
                    selected: {_isRegisterMode},
                    onSelectionChanged: (s) => setState(() {
                      _isRegisterMode = s.first;
                      _isRecoverMode = false;
                      _errorMsg = null;
                    }),
                  ),
                  const SizedBox(height: 16),
                  if (_comesFromDevice)
                    const Card(
                      margin: EdgeInsets.fromLTRB(4, 0, 4, 16),
                      child: Padding(
                        padding: EdgeInsets.all(16),
                        child: Text(
                            'Lo que anotaste sigue guardado en este dispositivo. Ahora $appName usa un servidor para compartir el hogar: crea una cuenta, puede ser con el mismo correo, y al entrar podrás pasar esos datos.'),
                      ),
                    ),

                  // Formulario Real de Registro o Login
                  Card(
                    elevation: 1,
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(20)),
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            _isRecoverMode
                                ? 'Recuperar mi Contraseña'
                                : _isRegisterMode
                                ? 'Crear mi Cuenta desde Cero'
                                : 'Ingresa con tus Credenciales',
                            style: const TextStyle(
                                fontSize: 18, fontWeight: FontWeight.bold),
                          ),
                          const SizedBox(height: 14),
                          if (_isRegisterMode) ...[
                            TextField(
                              controller: _nameCtrl,
                              textCapitalization: TextCapitalization.words,
                              decoration: const InputDecoration(
                                labelText: 'Tu Nombre Completo',
                                hintText: 'Ej. Alex Ejemplo',
                                prefixIcon: Icon(Icons.person_outline),
                              ),
                            ),
                            const SizedBox(height: 12),
                          ],
                          TextField(
                            controller: _emailCtrl,
                            keyboardType: TextInputType.emailAddress,
                            decoration: const InputDecoration(
                              labelText: 'Correo Electrónico',
                              hintText: 'tu@correo.com',
                              prefixIcon: Icon(Icons.email_outlined),
                            ),
                          ),
                          const SizedBox(height: 12),
                          if (_isRecoverMode) ...[
                            TextField(
                              controller: _codeCtrl,
                              textCapitalization: TextCapitalization.characters,
                              decoration: InputDecoration(
                                labelText: 'Código de recuperación',
                                hintText: 'ABCD-EFGH-JKMN-PQRS',
                                helperText: AppConfig.isShared
                                    ? 'Si no lo guardaste, quien es titular del hogar puede darte otro.'
                                    : 'Lo recibiste al crear tu cuenta.',
                                helperMaxLines: 2,
                                prefixIcon: const Icon(Icons.key_outlined),
                              ),
                            ),
                            const SizedBox(height: 12),
                          ],
                          TextField(
                            controller: _passCtrl,
                            obscureText: true,
                            decoration: InputDecoration(
                              labelText: _isRecoverMode
                                  ? 'Contraseña nueva'
                                  : 'Contraseña',
                              prefixIcon: const Icon(Icons.lock_outline),
                            ),
                          ),
                          if (_isRegisterMode || _isRecoverMode) ...[
                            const SizedBox(height: 12),
                            TextField(
                              controller: _confirmPassCtrl,
                              obscureText: true,
                              decoration: const InputDecoration(
                                labelText: 'Confirmar Contraseña',
                                prefixIcon: Icon(Icons.verified_user_outlined),
                              ),
                            ),
                            if (AppConfig.isShared && _isRegisterMode) ...[
                              const SizedBox(height: 12),
                              TextField(
                                controller: _inviteCtrl,
                                decoration: const InputDecoration(
                                  labelText: 'Invitación (opcional)',
                                  helperText:
                                      'Pega el enlace o código para unirte a un hogar.',
                                  prefixIcon: Icon(Icons.group_add_outlined),
                                ),
                              ),
                            ],
                          ],
                          if (_errorMsg != null) ...[
                            const SizedBox(height: 10),
                            Container(
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(
                                color: context.scheme.errorContainer,
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Text(
                                _errorMsg!,
                                style: TextStyle(
                                    color: context.scheme.onErrorContainer,
                                    fontSize: 12,
                                    fontWeight: FontWeight.bold),
                              ),
                            ),
                          ],
                          const SizedBox(height: 18),
                          FilledButton.icon(
                            onPressed: _submitting ? null : _submitAuth,
                            style: FilledButton.styleFrom(
                              padding: const EdgeInsets.symmetric(vertical: 14),
                            ),
                            icon: Icon(_isRegisterMode
                                ? Icons.check_circle_outline
                                : Icons.login),
                            label: Text(_submitting
                                ? 'Conectando...'
                                : _isRecoverMode
                                    ? 'Cambiar contraseña'
                                    : _isRegisterMode
                                        ? 'Crear cuenta'
                                        : 'Iniciar Sesión'),
                          ),
                          const SlowServerNote(),
                          if (!_isRegisterMode)
                            TextButton(
                              onPressed: () => setState(() {
                                _isRecoverMode = !_isRecoverMode;
                                _errorMsg = null;
                              }),
                              child: Text(_isRecoverMode
                                  ? 'Volver a iniciar sesión'
                                  : '¿Olvidaste tu contraseña?'),
                            ),
                        ],
                      ),
                    ),
                  ),
                  if (AppConfig.isShared) const LinkChildDeviceButton(),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
