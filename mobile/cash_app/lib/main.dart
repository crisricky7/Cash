import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'account_dialogs.dart';
import 'app_name.dart';
import 'backup.dart';
import 'api_client.dart';
import 'bank_import.dart';
import 'chores.dart';
import 'chores_view.dart';
import 'household_actions.dart';
import 'household_cards.dart';
import 'loans.dart';
import 'models.dart';
import 'money.dart';
import 'month_report.dart';
import 'planning.dart';
import 'providers.dart';
import 'reminders.dart';
import 'shopping_view.dart';
import 'storage.dart';
import 'theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  globalPrefs = await SharedPreferences.getInstance();
  await CashStorageEngine.migratePlainTextPasswords();
  runApp(const ProviderScope(child: CashApp()));
}

// ============================================================================
// UTILIDAD RESPONSIVA GLOBAL: MODAL ADAPTATIVO A PRUEBA DE TECLADO MÓVIL
// ============================================================================
Future<void> showAdaptiveSheetOrDialog({
  required BuildContext context,
  required Widget child,
}) {
  final width = MediaQuery.sizeOf(context).width;
  if (width >= 650) {
    return showDialog(
      context: context,
      builder: (_) => Dialog(
        insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 500),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: child,
          ),
        ),
      ),
    );
  } else {
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        final bottomInset = MediaQuery.viewInsetsOf(ctx).bottom;
        return Padding(
          padding: EdgeInsets.only(bottom: bottomInset),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 42,
                    height: 5,
                    margin: const EdgeInsets.only(bottom: 16),
                    decoration: BoxDecoration(
                      color: ctx.scheme.outlineVariant,
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                ),
                child,
              ],
            ),
          ),
        );
      },
    );
  }
}

String _frequencyName(int everyMonths) => switch (everyMonths) {
      1 => 'Cada mes',
      12 => 'Una vez al año',
      _ => 'Cada $everyMonths meses',
    };

String _billDetails(RecurringBillModel b, DateTime now, NumberFormat currency) {
  final amount = currency.format(b.amount);
  final verb = b.isIncome ? 'Llega' : 'Vence';
  if (b.everyMonths == 1) return '$verb el día ${b.dueDay} • $amount';
  final next = nextDueDate(b, now);
  return [
    '$verb el ${next.day} de ${monthName(next)}',
    amount,
    _frequencyName(b.everyMonths).toLowerCase(),
    if (!b.isIncome)
      'aparta ${currency.format(b.amount / b.everyMonths)} al mes',
  ].join(' • ');
}

/// Los pagos se abren desde el aviso de Hoy y desde cada lista.
void openBillPayment(
        BuildContext context, WidgetRef ref, RecurringBillModel bill) =>
    showAdaptiveSheetOrDialog(
      context: context,
      child: PayFromAccountForm(
        top: RecordedPayments(bill),
        title: bill.isIncome ? 'Recibir ${bill.title}' : 'Pagar ${bill.title}',
        isIncome: bill.isIncome,
        amount: bill.amount,
        suggestedCategory: bill.category,
        onPay: (account, category, amount) => ref
            .read(householdActionsProvider)
            .payBill(bill, account, category, amount),
      ),
    );

void openInstallmentPayment(
        BuildContext context, WidgetRef ref, CreditInstallmentModel item) =>
    showAdaptiveSheetOrDialog(
      context: context,
      child: PayFromAccountForm(
        title: 'Pagar cuota ${item.paidMonths + 1}/${item.totalMonths}',
        amount: item.nextQuota,
        amountIsFixed: true,
        onPay: (account, category, amount) => ref
            .read(householdActionsProvider)
            .payInstallment(item, account, category),
      ),
    );

class EditMenu extends StatelessWidget {
  final VoidCallback onEdit;
  final VoidCallback? onDelete; // Null si no se puede eliminar
  const EditMenu({super.key, required this.onEdit, required this.onDelete});

  @override
  Widget build(BuildContext context) => PopupMenuButton<VoidCallback>(
        tooltip: 'Opciones',
        onSelected: (action) => action(),
        itemBuilder: (_) => [
          PopupMenuItem(value: onEdit, child: const Text('Editar')),
          PopupMenuItem(
              value: onDelete,
              enabled: onDelete != null,
              child: const Text('Eliminar')),
        ],
      );
}

IconData getAccountTypeIcon(String type) {
  switch (type) {
    case 'Billetera Digital':
      return Icons.qr_code_2;
    case 'Efectivo':
      return Icons.payments_outlined;
    case 'Tarjeta de Crédito':
      return Icons.credit_card;
    case 'Ahorro':
      return Icons.savings_outlined;
    default:
      return Icons.account_balance;
  }
}

class CashLogo extends StatelessWidget {
  final double size;
  const CashLogo({super.key, required this.size});

  @override
  Widget build(BuildContext context) => CircleAvatar(
        radius: size / 2,
        backgroundColor: Theme.of(context).colorScheme.primary,
        foregroundColor: Theme.of(context).colorScheme.onPrimary,
        child: Icon(Icons.savings_outlined, size: size * 0.5),
      );
}

// ============================================================================
// APP PRINCIPAL
// ============================================================================
class CashApp extends ConsumerWidget {
  const CashApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(reminderSyncProvider);
    final session = ref.watch(authSessionProvider);
    final childDevice = ref.watch(childDeviceProvider);
    final isDark = ref.watch(isDarkModeProvider);
    final theme = childDevice != null ? kidsTheme : adultTheme;

    return MaterialApp(
      title: '$appName · Control de Gastos Personal y Familiar',
      debugShowCheckedModeBanner: false,
      locale: const Locale('es'),
      supportedLocales: const [Locale('es')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      themeMode: isDark ? ThemeMode.dark : ThemeMode.light,
      theme: theme(Brightness.light),
      darkTheme: theme(Brightness.dark),
      home: childDevice != null ? ChildHome(device: childDevice) : session == null ? const RealAuthScreen() : const HouseholdSync(child: CompleteHomeShell()),
    );
  }
}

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

  @override
  void initState() {
    super.initState();
    if (AppConfig.isShared) {
      final link = Uri.base.queryParameters;
      _inviteCtrl.text = link['invite'] ?? '';
      _emailCtrl.text = link['email'] ?? '';
      _isRegisterMode = _inviteCtrl.text.isNotEmpty;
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

// ============================================================================
// SHELL PRINCIPAL DE 5 PESTAÑAS
// ============================================================================
/// Trae los cambios de las demás personas al abrir la app, al volver a ella y cada minuto.
class HouseholdSync extends ConsumerStatefulWidget {
  final Widget child;
  const HouseholdSync({super.key, required this.child});
  @override
  ConsumerState<HouseholdSync> createState() => _HouseholdSyncState();
}

class _HouseholdSyncState extends ConsumerState<HouseholdSync>
    with WidgetsBindingObserver {
  Timer? _timer;

  void _refresh() => ref.read(householdActionsProvider).refresh();

  void _start() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(minutes: 1), (_) => _refresh());
    _refresh();
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (!AppConfig.isShared) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _start();
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Con el teléfono dormido, el cambio de día puede no haberse notado.
    if (state == AppLifecycleState.resumed) ref.invalidate(todayProvider);
    if (!AppConfig.isShared) return;
    if (state == AppLifecycleState.resumed) {
      _start();
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      _timer?.cancel();
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

class CompleteHomeShell extends ConsumerWidget {
  const CompleteHomeShell({super.key});

  void _openInvoiceScanner(BuildContext context) {
    showAdaptiveSheetOrDialog(
      context: context,
      child: const RealInvoiceScannerModal(),
    );
  }

  void _openManualForm(BuildContext context, {int initialType = 2}) {
    showAdaptiveSheetOrDialog(
      context: context,
      child: ManualTxFormModal(initialType: initialType),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(authSessionProvider);
    final navIdx = ref.watch(navIndexProvider);
    final isDark = ref.watch(isDarkModeProvider);
    final isFamily = ref.watch(isFamilyModeProvider);
    final members = ref.watch(householdMembersProvider);
    final sync = ref.watch(syncStatusProvider);

    final pages = [
      const TodayDashboardView(),
      const WalletsAndCatalogsView(),
      const CopilotCardsAndGoalsView(),
      const FamilyView(),
      const ChoresView(),
    ];
    final waiting = ref.watch(childrenProvider).fold(0, (s, c) => s + c.requests.length);

    return LayoutBuilder(
      builder: (context, constraints) {
        final isWide = constraints.maxWidth >= 900;

        return Scaffold(
          appBar: AppBar(
            titleSpacing: 12,
            title: Row(
              children: [
                const CashLogo(size: 42),
                const SizedBox(width: 10),
                Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(appName,
                            style: TextStyle(
                                fontWeight: FontWeight.bold, fontSize: 18)),
                        Text(
                          isFamily
                              ? '${session?.fullName} • Modo Familiar (${members.length} miembros)'
                              : '${session?.fullName} • Modo Personal',
                          overflow: TextOverflow.ellipsis,
                          style:
                              TextStyle(fontSize: 11, color: context.scheme.onSurfaceVariant),
                        ),
                      ],
                    ),
                ),
              ],
            ),
            actions: [
              if (AppConfig.isShared)
                IconButton(
                  tooltip: 'Actualizar',
                  icon: const Icon(Icons.refresh),
                  onPressed: sync.loading
                      ? null
                      : ref.read(householdActionsProvider).refresh,
                ),
              IconButton(
                tooltip: 'Lector de Facturas XML (SRI)',
                icon: const Icon(Icons.document_scanner_outlined),
                onPressed: () => _openInvoiceScanner(context),
              ),
              IconButton(
                tooltip: isDark ? 'Modo Claro' : 'Modo Oscuro',
                icon: Icon(isDark ? Icons.light_mode : Icons.dark_mode),
                onPressed: () =>
                    ref.read(isDarkModeProvider.notifier).state = !isDark,
              ),
              IconButton(
                tooltip: 'Cerrar sesión',
                icon: const Icon(Icons.logout),
                onPressed: () async {
                  if (sync.pending > 0 &&
                      !await confirmAction(context,
                          title: 'Cerrar sesión',
                          message:
                              'Tienes ${sync.pending} movimientos por enviar. Se quedan en este dispositivo y se envían cuando vuelvas a entrar aquí con tu cuenta.',
                          action: 'Cerrar sesión')) {
                    return;
                  }
                  ref.read(navIndexProvider.notifier).state = 0;
                  await ref.read(householdActionsProvider).signOut();
                },
              ),
            ],
          ),
          body: Row(
            children: [
              if (isWide)
                NavigationRail(
                  extended: constraints.maxWidth >= 1150,
                  selectedIndex: navIdx,
                  onDestinationSelected: (i) =>
                      ref.read(navIndexProvider.notifier).state = i,
                  destinations: [
                    const NavigationRailDestination(
                      icon: Icon(Icons.wb_sunny_outlined),
                      selectedIcon: Icon(Icons.wb_sunny),
                      label: Text('Hoy & Facturas XML'),
                    ),
                    const NavigationRailDestination(
                      icon: Icon(Icons.account_balance_wallet_outlined),
                      selectedIcon: Icon(Icons.account_balance_wallet),
                      label: Text('Billeteras & Rubros'),
                    ),
                    const NavigationRailDestination(
                      icon: Icon(Icons.insights_outlined),
                      selectedIcon: Icon(Icons.insights),
                      label: Text('Diferidos, Metas & 50/30/20'),
                    ),
                    const NavigationRailDestination(
                      icon: Icon(Icons.group_add_outlined),
                      selectedIcon: Icon(Icons.group_add),
                      label: Text('Familia'),
                    ),
                    NavigationRailDestination(
                      icon: Badge.count(count: waiting, isLabelVisible: waiting > 0, child: const Icon(Icons.task_alt)),
                      label: const Text('Tareas'),
                    ),
                  ],
                ),
              if (isWide) const VerticalDivider(width: 1),
              Expanded(
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 1050),
                    child: Column(
                      children: [
                        if (sync.loading) const LinearProgressIndicator(),
                        if (sync.error != null)
                          MaterialBanner(
                            content: Text(sync.pending == 0
                                ? sync.error!
                                : '${sync.error!} Movimientos por enviar: ${sync.pending}.'),
                            actions: [
                              TextButton(
                                onPressed:
                                    ref.read(householdActionsProvider).refresh,
                                child: const Text('Reintentar'),
                              ),
                            ],
                          ),
                        Expanded(
                          child: AppConfig.isShared && !sync.loadedOnce
                              ? Center(
                                  child: Text(sync.error == null
                                      ? 'Cargando los datos de tu hogar...'
                                      : 'Todavía no se cargaron tus datos.'))
                              : pages[navIdx],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
          bottomNavigationBar: isWide
              ? null
              : NavigationBar(
                  selectedIndex: navIdx,
                  onDestinationSelected: (i) =>
                      ref.read(navIndexProvider.notifier).state = i,
                  destinations: [
                    const NavigationDestination(
                        icon: Icon(Icons.wb_sunny_outlined), label: 'Hoy'),
                    const NavigationDestination(
                        icon: Icon(Icons.account_balance_wallet_outlined),
                        label: 'Billeteras'),
                    const NavigationDestination(
                        icon: Icon(Icons.insights_outlined), label: 'Copiloto'),
                    const NavigationDestination(
                        icon: Icon(Icons.group_add_outlined),
                        label: 'Familia'),
                    NavigationDestination(
                        icon: Badge.count(count: waiting, isLabelVisible: waiting > 0, child: const Icon(Icons.task_alt)),
                        label: 'Tareas'),
                  ],
                ),
          floatingActionButton: (AppConfig.isShared && !sync.loadedOnce) || pages[navIdx] is ChoresView
              ? null
              : FloatingActionButton.extended(
            onPressed: () => _openManualForm(context),
            icon: const Icon(Icons.add),
            label: const Text('Registrar'),
          ),
        );
      },
    );
  }
}

// ============================================================================
// LECTOR DE FACTURAS ELECTRÓNICAS XML (SRI ECUADOR) Y FACTURA MANUAL
// ============================================================================
class RealInvoiceScannerModal extends ConsumerStatefulWidget {
  const RealInvoiceScannerModal({super.key});
  @override
  ConsumerState<RealInvoiceScannerModal> createState() =>
      _RealInvoiceScannerModalState();
}

class _RealInvoiceScannerModalState
    extends ConsumerState<RealInvoiceScannerModal> {
  final _xmlPasteCtrl = TextEditingController();
  final _merchantCtrl = TextEditingController();
  final _totalCtrl = TextEditingController();
  String? _selectedAccount;
  String? _selectedCategory;
  double? _iva;

  void _parseSriXml(String xmlContent) {
    final invoice = SriInvoice.parse(xmlContent);
        setState(() {
      _iva = invoice.iva;
      if (invoice.merchant != null) _merchantCtrl.text = invoice.merchant!;
      if (invoice.total != null) {
        _totalCtrl.text = invoice.total!.toStringAsFixed(2);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(authSessionProvider);
    final accounts = ref.watch(moneyAccountsProvider);
    final categories =
        ref.watch(categoriesProvider).where((c) => c.type == 2).toList();

    final total = parseAmount(_totalCtrl.text) ?? 0.0;

    if (_selectedAccount == null ||
        !accounts.any((a) => a.name == _selectedAccount)) {
      _selectedAccount = accounts.isNotEmpty ? accounts.first.name : null;
    }
    if (_selectedCategory == null ||
        !categories.any((c) => c.name == _selectedCategory)) {
      _selectedCategory = categories.isNotEmpty ? categories.first.name : null;
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Icon(Icons.receipt_long, color: context.scheme.primary),
            SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Lector Real de Facturas (XML SRI / Manual)',
                      style:
                          TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                  Text(
                      'Pega el XML de tu factura electrónica o ingresa el comercio y total',
                      style: TextStyle(fontSize: 12, color: context.scheme.onSurfaceVariant)),
                ],
              ),
            ),
          ],
        ),
        const Divider(height: 22),
        TextField(
          controller: _xmlPasteCtrl,
          maxLines: 2,
          onChanged: _parseSriXml,
          decoration: const InputDecoration(
            labelText: 'Opcional: Pega aquí el contenido XML de la factura SRI',
            hintText: '<factura>...<razonSocial>Comercio</razonSocial><importeTotal>45.00</importeTotal>...',
            prefixIcon: Icon(Icons.code),
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _merchantCtrl,
          onChanged: (_) => setState(() {}),
          decoration: const InputDecoration(
            labelText: 'Comercio / Emisor de la Factura',
            prefixIcon: Icon(Icons.storefront),
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _totalCtrl,
          onChanged: (_) => setState(() {}),
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: const InputDecoration(
            labelText: 'Valor Total Factura (USD)',
            prefixIcon: Icon(Icons.attach_money),
          ),
        ),
        const SizedBox(height: 12),
        if (accounts.isNotEmpty)
          DropdownButtonFormField<String>(
            value: _selectedAccount,
            isExpanded: true,
            decoration:
                const InputDecoration(labelText: 'Cuenta o Billetera de Pago'),
            items: accounts
                .map((a) => DropdownMenuItem(
                      value: a.name,
                      child: Text('${a.name} (${a.type})',
                          overflow: TextOverflow.ellipsis),
                    ))
                .toList(),
            onChanged: (v) => setState(() => _selectedAccount = v),
          ),
        const SizedBox(height: 12),
        if (categories.isNotEmpty)
          DropdownButtonFormField<String>(
            value: _selectedCategory,
            isExpanded: true,
            decoration: const InputDecoration(
                labelText: 'Rubro de Gasto / Deducible'),
            items: categories
                .map((c) => DropdownMenuItem(
                      value: c.name,
                      child: Text(c.name, overflow: TextOverflow.ellipsis),
                    ))
                .toList(),
            onChanged: (v) => setState(() => _selectedCategory = v),
          ),
        const SizedBox(height: 14),
        if (_iva != null)
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: context.scheme.secondaryContainer,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Text(
            'IVA según el XML: \$${_iva!.toStringAsFixed(2)} USD',
            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
          ),
        ),
        const SizedBox(height: 20),
        Row(
          children: [
            Expanded(
              child: OutlinedButton(
                style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 14)),
                onPressed: () => Navigator.pop(context),
                child: const Text('Cancelar'),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              flex: 2,
              child: SaveButton(
                label: 'Guardar factura',
                onPressed: () async {
                  if (total <= 0 ||
                      _selectedAccount == null ||
                      _selectedCategory == null ||
                      user == null) return;
                  final merchant = _merchantCtrl.text.trim().isEmpty
                      ? 'Factura Electrónica'
                      : _merchantCtrl.text.trim();
                  final saved = await runAction(
                    context,
                    () => ref.read(householdActionsProvider).addMovement(TxItem(
                          id: newLocalId(),
                          description: _iva == null
                              ? merchant
                              : '$merchant (IVA: \$${_iva!.toStringAsFixed(2)})',
                          amount: total,
                          type: 2,
                          categoryName: _selectedCategory!,
                          accountName: _selectedAccount!,
                          memberName: user.fullName,
                        )),
                  );
                  if (saved && context.mounted) Navigator.pop(context);
                },
              ),
            ),
          ],
        ),
      ],
    );
  }
}

// ============================================================================
// PESTAÑA 1: "HOY" (RESUMEN Y MOVIMIENTOS)
// ============================================================================
class TodayDashboardView extends ConsumerStatefulWidget {
  const TodayDashboardView({super.key});
  @override
  ConsumerState<TodayDashboardView> createState() => _TodayDashboardViewState();
}

class _TodayDashboardViewState extends ConsumerState<TodayDashboardView> {
  final _magicInputCtrl = TextEditingController();
  String? _selectedAuthor;
  bool _savingQuick = false;

  Future<void> _executeMagicInput(String rawInput) async {
    final user = ref.read(authSessionProvider);
    if (user == null) return;
    final accounts = ref.read(moneyAccountsProvider);
    final categories = ref.read(categoriesProvider);
    final parsed = SmartInputParser.parse(rawInput, accounts, categories);

    if (parsed == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
              'Escribe concepto y monto. Ejemplo: "Almuerzo 8.50 deuna" o "Sueldo 1200"'),
        ),
      );
      return;
    }

    if (_savingQuick) return;
    setState(() => _savingQuick = true);
    final saved = await runAction(
      context,
      () => ref.read(householdActionsProvider).addMovement(TxItem(
            id: newLocalId(),
            description: parsed.description,
            amount: parsed.amount,
            type: parsed.type,
            categoryName: parsed.category,
            accountName: parsed.accountName,
            memberName: _selectedAuthor ?? user.fullName,
          )),
    );
    if (!mounted) return;
    setState(() => _savingQuick = false);
    if (saved) _magicInputCtrl.clear();
  }

  Future<void> _deleteTransactionAndRevertBalance(TxItem tx) async {
    final deleted = await runAction(
        context, () => ref.read(householdActionsProvider).deleteMovement(tx));
    if (deleted && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
            content: Text('Movimiento eliminado y saldo actualizado.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final accounts = ref.watch(moneyAccountsProvider);
    final allTx = ref.watch(transactionsListProvider);
    final bills = ref.watch(recurringBillsProvider);
    final installments = ref.watch(installmentsProvider);
    final members = ref.watch(householdMembersProvider);
    final isFamily = ref.watch(isFamilyModeProvider);
    final selectedMember = ref.watch(selectedMemberFilterProvider);
    final searchQuery = ref.watch(searchQueryProvider);
    final currency = NumberFormat.currency(symbol: '\$', decimalDigits: 2);

    if (members.isNotEmpty &&
        (_selectedAuthor == null ||
            !members.any((m) => m.name == _selectedAuthor))) {
      _selectedAuthor = members.first.name;
    }

    final totalBalance = accounts.fold(0.0, (s, a) => s + a.balance);
    final loans = ref.watch(loansProvider);
    final netWorth = totalBalance + loans.fold(0.0, (s, a) => s + a.balance);
    final bankBalance = accounts
        .where((a) =>
            a.type == 'Banco' || a.type == 'Ahorro' || a.type == 'Cooperativa')
        .fold(0.0, (s, a) => s + a.balance);
    final digitalWalletBalance = accounts
        .where((a) => a.type == 'Billetera Digital')
        .fold(0.0, (s, a) => s + a.balance);
    final cashBalance =
        accounts.where((a) => a.type == 'Efectivo').fold(0.0, (s, a) => s + a.balance);

    final now = ref.watch(todayProvider);
    final monthTx = transactionsInMonth(allTx, now);
    final income =
        monthTx.where((t) => t.type == 1).fold(0.0, (s, t) => s + t.amount);
    final expense =
        monthTx.where((t) => t.type == 2).fold(0.0, (s, t) => s + t.amount);
    final savingsRate =
        income > 0 ? ((income - expense) / income * 100).clamp(0.0, 100.0) : 0.0;

    final due = duePayments(bills, installments, allTx, now, loans: loans);
    final pendingPayments = due
        .where((p) => !p.isIncome)
        .fold(0.0, (s, p) => s + p.amount);
    final freeMonthMoney =
        (totalBalance - pendingPayments).clamp(0.0, double.infinity);

    final daysInMonth = DateUtils.getDaysInMonth(now.year, now.month);
    final remainingDays = (daysInMonth - now.day + 1).clamp(1, 31);
    final safeToSpendToday = freeMonthMoney / remainingDays;

    final txAuthors =
        monthTx.where((t) => t.type == 2).map((t) => t.memberName).toSet().toList();
    final filteredTx = allTx.where((t) {
      final matchesMember =
          selectedMember == null || t.memberName == selectedMember;
      final matchesSearch = searchQuery.isEmpty ||
          t.description.toLowerCase().contains(searchQuery.toLowerCase()) ||
          t.categoryName.toLowerCase().contains(searchQuery.toLowerCase()) ||
          t.accountName.toLowerCase().contains(searchQuery.toLowerCase());
      return matchesMember && matchesSearch;
    }).toList();

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 104),
      children: [
        const DeviceDataCard(),
        // 1. TARJETA PRINCIPAL DE DISPONIBLE DIARIO Y SALDOS
        Card(
          elevation: 0,
          color: Theme.of(context).colorScheme.primaryContainer,
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 16,
                  runSpacing: 12,
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          isFamily
                              ? 'Disponible para gastar hoy en familia ($remainingDays días restantes):'
                              : 'Disponible para gastar hoy ($remainingDays días restantes):',
                          style: const TextStyle(
                              fontSize: 13, fontWeight: FontWeight.w600),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          currency.format(safeToSpendToday),
                          style: const TextStyle(
                              fontSize: 36, fontWeight: FontWeight.bold),
                        ),
                        if (pendingPayments > 0)
                          Text(
                              'Ya descuenta ${currency.format(pendingPayments)} de pagos de este mes',
                              style: const TextStyle(fontSize: 12)),
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 12,
                          children: [
                            Text('▲ Ingresos del mes: ${currency.format(income)}',
                                style: TextStyle(
                                    color: context.cashColors.income,
                                    fontWeight: FontWeight.bold,
                                    fontSize: 12)),
                            Text('▼ Gastos del mes: ${currency.format(expense)}',
                                style: TextStyle(
                                    color: context.cashColors.expense,
                                    fontWeight: FontWeight.bold,
                                    fontSize: 12)),
                          ],
                        ),
                      ],
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 10),
                      decoration: BoxDecoration(
                        color: Theme.of(context)
                            .colorScheme
                            .surface
                            .withOpacity(0.9),
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Column(
                        children: [
                          const Text('Patrimonio Total',
                              style: TextStyle(
                                  fontSize: 11, fontWeight: FontWeight.bold)),
                          Text(currency.format(netWorth),
                              style: TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.bold,
                                  color: context.scheme.primary)),
                          Text('Tasa Ahorro: ${savingsRate.toStringAsFixed(0)}%',
                              style: const TextStyle(fontSize: 11)),
                          if (loans.any((l) => l.balance != 0))
                            Text(loanSummary(loans),
                                style: const TextStyle(fontSize: 11)),
                        ],
                      ),
                    ),
                  ],
                ),
                const Divider(height: 22),
                Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  children: [
                    _BalancePill(
                      icon: Icons.account_balance,
                      label: 'Bancos y Ahorros',
                      amount: currency.format(bankBalance),
                    ),
                    _BalancePill(
                      icon: Icons.qr_code_2,
                      label: 'Saldo Billetera Digital',
                      amount: currency.format(digitalWalletBalance),
                      highlight: true,
                    ),
                    _BalancePill(
                      icon: Icons.payments_outlined,
                      label: 'Efectivo Disponible',
                      amount: currency.format(cashBalance),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),

        // 2. BARRA DE REGISTRO RÁPIDO EN 3 SEGUNDOS
        Card(
          elevation: 1,
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.bolt, color: context.scheme.primary, size: 18),
                        SizedBox(width: 6),
                        Text(
                          'Registro Rápido en 1 Línea',
                          style: TextStyle(
                              fontWeight: FontWeight.bold, fontSize: 14),
                        ),
                      ],
                    ),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (!AppConfig.isShared && isFamily && members.isNotEmpty)
                          DropdownButton<String>(
                            value: _selectedAuthor,
                            underline: const SizedBox.shrink(),
                            isDense: true,
                            items: members
                                .map((m) => DropdownMenuItem(
                                      value: m.name,
                                      child: Text('Por: ${m.name}',
                                          style: const TextStyle(fontSize: 12)),
                                    ))
                                .toList(),
                            onChanged: (v) =>
                                setState(() => _selectedAuthor = v),
                          ),
                        const SizedBox(width: 6),
                        TextButton.icon(
                          style: TextButton.styleFrom(
                              visualDensity: VisualDensity.compact),
                          onPressed: () => showAdaptiveSheetOrDialog(
                            context: context,
                            child: const RealInvoiceScannerModal(),
                          ),
                          icon: const Icon(Icons.receipt_long, size: 16),
                          label: const Text('Factura XML',
                              style: TextStyle(fontSize: 12)),
                        ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _magicInputCtrl,
                        onSubmitted: _executeMagicInput,
                        decoration: const InputDecoration(
                          hintText:
                              'Escribe ej: "Sueldo 1500" o "Almuerzo 6.50 deuna"',
                          isDense: true,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    FilledButton(
                      onPressed: _savingQuick
                          ? null
                          : () => _executeMagicInput(_magicInputCtrl.text),
                      style: FilledButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 16, vertical: 14),
                      ),
                      child: const Icon(Icons.send, size: 18),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        AlertsCard(
          due: due,
          onPay: (p) => p.bill != null
              ? openBillPayment(context, ref, p.bill!)
              : p.loan != null
                  ? openLoanPayment(context, p.loan!)
                  : openInstallmentPayment(context, ref, p.installment!),
        ),
        const ShoppingCard(),
        const SizedBox(height: 18),

        // 3. HISTORIAL DE MOVIMIENTOS
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            const Text('Movimientos',
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
            Text('${filteredTx.length} registros',
                style: TextStyle(fontSize: 12, color: context.scheme.onSurfaceVariant)),
          ],
        ),
        const SizedBox(height: 8),
        if (txAuthors.length > 1) ...[
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              ChoiceChip(
                label: Text('Todos (${currency.format(expense)})'),
                selected: selectedMember == null,
                onSelected: (_) => ref
                    .read(selectedMemberFilterProvider.notifier)
                    .state = null,
              ),
              ...txAuthors.map((m) {
                final mSpent = monthTx
                    .where((t) => t.type == 2 && t.memberName == m)
                    .fold(0.0, (s, t) => s + t.amount);
                return ChoiceChip(
                  label: Text('$m (${currency.format(mSpent)})'),
                  selected: selectedMember == m,
                  onSelected: (_) =>
                      ref.read(selectedMemberFilterProvider.notifier).state = m,
                );
              }),
            ],
          ),
          const SizedBox(height: 8),
        ],
        if (allTx.isNotEmpty) ...[
          TextField(
            onChanged: (v) => ref.read(searchQueryProvider.notifier).state = v,
            decoration: const InputDecoration(
              hintText: 'Buscar por descripción, categoría o cuenta...',
              prefixIcon: Icon(Icons.search),
              isDense: true,
            ),
          ),
          const SizedBox(height: 10),
        ],
        if (filteredTx.isEmpty)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                children: [
                  Icon(Icons.inbox_outlined,
                      size: 40, color: context.scheme.onSurfaceVariant),
                  const SizedBox(height: 8),
                  const Text('Tu cuenta está limpia y lista para usar',
                      style: TextStyle(fontWeight: FontWeight.bold)),
                  const SizedBox(height: 4),
                  Text(
                    'Registra tu saldo inicial en la pestaña "Billeteras" o anota tu primer ingreso/gasto con el botón "+ Registrar".',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 12, color: context.scheme.onSurfaceVariant),
                  ),
                ],
              ),
            ),
          ),
        ...filteredTx.map((t) {
          final isInc = t.type == 1;
          final isTransfer = t.type == 3;
          final fgColor = isTransfer
              ? context.cashColors.transfer
              : (isInc ? context.cashColors.income : context.cashColors.expense);

          return Card(
            margin: const EdgeInsets.only(bottom: 8),
            clipBehavior: Clip.antiAlias,
            child: ListTile(
              onTap: () => showAdaptiveSheetOrDialog(
                  context: context, child: ManualTxFormModal(existing: t)),
              leading: CircleAvatar(
                backgroundColor: fgColor.withOpacity(0.12),
                child: Icon(
                  t.isPending
                      ? (t.sendError == null
                          ? Icons.schedule_send_outlined
                          : Icons.error_outline)
                      : isTransfer
                      ? Icons.swap_horiz
                      : (isInc ? Icons.arrow_downward : Icons.arrow_upward),
                  color: fgColor,
                  size: 18,
                ),
              ),
              title: Text(t.description,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.bold)),
              subtitle: Text(
                t.sendError != null
                    ? 'No se pudo enviar: ${t.sendError}'
                    : t.isPending
                        ? 'Por enviar • ${t.accountName}'
                        : isTransfer
                    ? '${t.accountName} → ${t.destinationAccountName ?? ""} • ${DateFormat("dd/MM HH:mm").format(t.date)}'
                    : '${DateFormat("dd/MM").format(t.date)} • ${t.categoryName} • ${t.accountName} • ${t.memberName}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 12),
              ),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '${isTransfer ? '⇄ ' : (isInc ? '+' : '-')}${currency.format(t.amount)}',
                    style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 14,
                        color: fgColor),
                  ),
                  IconButton(
                    tooltip: 'Eliminar movimiento y revertir saldo',
                    icon: Icon(Icons.delete_outline,
                        size: 18, color: context.scheme.onSurfaceVariant),
                    onPressed: () => _deleteTransactionAndRevertBalance(t),
                  ),
                ],
              ),
            ),
          );
        }),
      ],
    );
  }
}

class _BalancePill extends StatelessWidget {
  final IconData icon;
  final String label;
  final String amount;
  final bool highlight;

  const _BalancePill({
    required this.icon,
    required this.label,
    required this.amount,
    this.highlight = false,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: highlight
            ? context.scheme.primary
            : Theme.of(context).colorScheme.surface.withOpacity(0.85),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 18, color: highlight ? context.scheme.onPrimary : context.scheme.primary),
          const SizedBox(width: 8),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label,
                  style: TextStyle(
                      fontSize: 11,
                      color:
                          highlight ? context.scheme.onPrimary : context.scheme.onSurfaceVariant)),
              Text(amount,
                  style: TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 14,
                      color: highlight ? context.scheme.onPrimary : null)),
            ],
          ),
        ],
      ),
    );
  }
}

// ============================================================================
// PESTAÑA 2: BILLETERAS, CUENTAS (EDITAR/CREAR/BORRAR), PAGOS FIJOS Y RUBROS
// ============================================================================
class WalletsAndCatalogsView extends ConsumerWidget {
  const WalletsAndCatalogsView({super.key});

  void _openAccountForm(BuildContext context,
      {String defaultType = 'Billetera Digital', AccountModel? existing}) {
    showAdaptiveSheetOrDialog(
      context: context,
      child: _AccountCrudForm(defaultType: defaultType, existing: existing),
    );
  }

  void _openAddCategoryModal(BuildContext context, {int defaultType = 2}) {
    showAdaptiveSheetOrDialog(
      context: context,
      child: _AddCategoryForm(defaultType: defaultType),
    );
  }

  void _openAddRecurringBillModal(BuildContext context) {
    showAdaptiveSheetOrDialog(
      context: context,
      child: const _AddRecurringBillForm(),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(authSessionProvider);
    final accounts = ref.watch(moneyAccountsProvider);
    final categories = ref.watch(categoriesProvider);
    final bills = ref.watch(recurringBillsProvider);
    final allTx = ref.watch(transactionsListProvider);
    final now = ref.watch(todayProvider);
    final monthTx = transactionsInMonth(allTx, now);
    final expenseCats = categories.where((c) => c.type == 2).toList();
    final incomeCats = categories.where((c) => c.type == 1).toList();
    final currency = NumberFormat.currency(symbol: '\$', decimalDigits: 2);

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 104),
      children: [
        // 1. CUENTAS BANCARIAS Y BILLETERAS DIGITALES (CREAR, EDITAR SALDO Y BORRAR)
        Wrap(
          spacing: 10,
          runSpacing: 10,
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            const Text('1. Cuentas y Billeteras Digitales',
                style: TextStyle(fontSize: 19, fontWeight: FontWeight.bold)),
            Wrap(
              spacing: 8,
              children: [
                FilledButton.tonalIcon(
                  onPressed: () => _openAccountForm(context,
                      defaultType: 'Billetera Digital'),
                  icon: const Icon(Icons.qr_code_2, size: 18),
                  label: const Text('+ Billetera Digital'),
                ),
                FilledButton.icon(
                  onPressed: () =>
                      _openAccountForm(context, defaultType: 'Banco'),
                  icon: const Icon(Icons.add, size: 18),
                  label: const Text('+ Cuenta'),
                ),
              ],
            ),
          ],
        ),
        const SizedBox(height: 10),
        ...accounts.map((a) {
          final isDigital = a.type == 'Billetera Digital';
          return Card(
            margin: const EdgeInsets.only(bottom: 8),
            child: ListTile(
              leading: CircleAvatar(
                backgroundColor: isDigital ? context.scheme.primary : null,
                foregroundColor: isDigital ? context.scheme.onPrimary : null,
                child: Icon(getAccountTypeIcon(a.type), size: 20),
              ),
              title: Text(a.name,
                  style: const TextStyle(fontWeight: FontWeight.bold)),
              subtitle:
                  Text('Tipo: ${a.type} • Saldo: ${currency.format(a.balance)}'),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    tooltip: 'Editar cuenta',
                    icon: Icon(Icons.edit_outlined, color: context.scheme.primary),
                    onPressed: () => _openAccountForm(context,
                        defaultType: a.type, existing: a),
                  ),
                  IconButton(
                    tooltip: 'Eliminar cuenta',
                    icon: Icon(Icons.delete_outline, color: context.scheme.error),
                    onPressed: accounts.length <= 1 || user == null
                        ? null
                        : () => runAction(context, () => ref.read(householdActionsProvider).deleteAccount(a)),
                  ),
                ],
              ),
            ),
          );
        }),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: () => showAdaptiveSheetOrDialog(
                context: context, child: const BankImportForm()),
            icon: const Icon(Icons.upload_file, size: 18),
            label: const Text('Traer movimientos del banco'),
          ),
        ),
        const SizedBox(height: 22),
        const LoansSection(),
        const SizedBox(height: 22),

        // 2. PAGOS FIJOS DEL MES (CREAR, MARCAR PAGADO Y BORRAR)
        Wrap(
          spacing: 10,
          runSpacing: 8,
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            const Text('3. Pagos e Ingresos Fijos',
                style: TextStyle(fontSize: 19, fontWeight: FontWeight.bold)),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                FilledButton.tonalIcon(
                  onPressed: () => _openAddRecurringBillModal(context),
                  icon: const Icon(Icons.add_alarm, size: 18),
                  label: const Text('+ Nuevo Pago Fijo'),
                ),
                FilledButton.tonalIcon(
                  onPressed: () => showAdaptiveSheetOrDialog(
                      context: context,
                      child: const _AddRecurringBillForm(isIncome: true)),
                  icon: const Icon(Icons.event_repeat, size: 18),
                  label: const Text('+ Ingreso Fijo'),
                ),
              ],
            ),
          ],
        ),
        const SizedBox(height: 8),
        const RemindersSwitch(),
        if (bills.isEmpty)
          Card(
            child: Padding(
              padding: EdgeInsets.all(16),
              child: Text(
                'No tienes pagos fijos configurados. Agrega internet, luz, arriendo o colegiaturas con "+ Nuevo Pago Fijo", y tu sueldo con "+ Ingreso Fijo".',
                style: TextStyle(fontSize: 12, color: context.scheme.onSurfaceVariant),
              ),
            ),
          ),
        ...bills.map((b) => Card(
              margin: const EdgeInsets.only(bottom: 8),
              child: ListTile(
                leading: Icon(b.isPaidIn(now) ? Icons.check_circle : b.isDueIn(now) ? Icons.schedule : Icons.event_outlined,
                    color: b.isPaidIn(now) ? context.cashColors.done : b.isDueIn(now) ? context.cashColors.waiting : null),
                title: Text(b.title,
                    style: const TextStyle(fontWeight: FontWeight.bold)),
                subtitle: Text(_billDetails(b, now, currency)),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (b.isPaidIn(now))
                      Chip(label: Text(b.isIncome ? 'Recibido' : 'Pagado'))
                    else if (b.isDueIn(now))
                      FilledButton.tonal(
                        onPressed: () => openBillPayment(context, ref, b),
                        child: Text(b.isIncome ? 'Recibir' : 'Pagar'),
                      ),
                    EditMenu(
                      onEdit: () => showAdaptiveSheetOrDialog(
                          context: context,
                          child: _AddRecurringBillForm(existing: b)),
                      onDelete: () => runAction(context, () => ref.read(householdActionsProvider).deleteBill(b)),
                    ),
                  ],
                ),
              ),
            )),
        const SizedBox(height: 22),

        // 3. RUBROS DE GASTO
        Wrap(
          spacing: 10,
          runSpacing: 8,
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            const Text('4. Tipos de Gastos y Presupuestos Mensuales',
                style: TextStyle(fontSize: 19, fontWeight: FontWeight.bold)),
            FilledButton.tonalIcon(
              onPressed: () => _openAddCategoryModal(context, defaultType: 2),
              icon: const Icon(Icons.add, size: 18),
              label: const Text('+ Rubro de Gasto'),
            ),
          ],
        ),
        const SizedBox(height: 10),
        ...expenseCats.map((c) {
          final spent = monthTx
              .where((t) => t.type == 2 && t.categoryName == c.name)
              .fold(0.0, (s, t) => s + t.amount);
          final progress = c.monthlyBudget > 0
              ? (spent / c.monthlyBudget).clamp(0.0, 1.0)
              : 0.0;
          return Card(
            margin: const EdgeInsets.only(bottom: 8),
            child: ListTile(
              title: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                      child: Text(c.name,
                          style:
                              const TextStyle(fontWeight: FontWeight.bold))),
                  Text(
                      c.monthlyBudget > 0
                          ? '${currency.format(spent)} / ${currency.format(c.monthlyBudget)}'
                          : '${currency.format(spent)}, sin tope',
                      style: const TextStyle(fontSize: 12)),
                ],
              ),
              subtitle: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const SizedBox(height: 6),
                  LinearProgressIndicator(
                    value: progress,
                    minHeight: 7,
                    borderRadius: BorderRadius.circular(4),
                    color: progress > 0.85 ? context.scheme.error : null,
                  ),
                  const SizedBox(height: 4),
                  Text(c.bucket503020, style: const TextStyle(fontSize: 11)),
                ],
              ),
              trailing: EditMenu(
                onEdit: () => showAdaptiveSheetOrDialog(
                    context: context, child: _AddCategoryForm(existing: c)),
                onDelete: expenseCats.length <= 1 || user == null
                    ? null
                    : () => runAction(context, () => ref.read(householdActionsProvider).deleteCategory(c)),
              ),
            ),
          );
        }),
        const SizedBox(height: 22),

        // 4. RUBROS DE INGRESO
        Wrap(
          spacing: 10,
          runSpacing: 8,
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            const Text('5. Tipos de Ingresos',
                style: TextStyle(fontSize: 19, fontWeight: FontWeight.bold)),
            FilledButton.tonalIcon(
              onPressed: () => _openAddCategoryModal(context, defaultType: 1),
              icon: const Icon(Icons.add, size: 18),
              label: const Text('+ Rubro de Ingreso'),
            ),
          ],
        ),
        const SizedBox(height: 10),
        ...incomeCats.map((c) => Card(
              margin: const EdgeInsets.only(bottom: 8),
              child: ListTile(
                leading: CircleAvatar(
                  backgroundColor: context.cashColors.income.withOpacity(0.12),
                  child: Icon(Icons.trending_up,
                      color: context.cashColors.income, size: 18),
                ),
                title: Text(c.name,
                    style: const TextStyle(fontWeight: FontWeight.bold)),
                trailing: EditMenu(
                onEdit: () => showAdaptiveSheetOrDialog(
                    context: context, child: _AddCategoryForm(existing: c)),
                onDelete: incomeCats.length <= 1 || user == null
                    ? null
                    : () => runAction(context, () => ref.read(householdActionsProvider).deleteCategory(c)),
              ),
              ),
            )),
      ],
    );
  }
}

class _AccountCrudForm extends ConsumerStatefulWidget {
  final String defaultType;
  final AccountModel? existing;

  const _AccountCrudForm({required this.defaultType, this.existing});

  @override
  ConsumerState<_AccountCrudForm> createState() => _AccountCrudFormState();
}

class _AccountCrudFormState extends ConsumerState<_AccountCrudForm> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _balanceCtrl;
  late String _selectedType;
  late final String _initialBalance;
  String? _balanceError;

  @override
  void initState() {
    super.initState();
    _selectedType = widget.existing?.type ?? widget.defaultType;
    _nameCtrl = TextEditingController(text: widget.existing?.name ?? '');
    _balanceCtrl = TextEditingController(
        text: widget.existing != null
            ? widget.existing!.balance.toStringAsFixed(2)
            : '0.00');
    _initialBalance = _balanceCtrl.text;
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(authSessionProvider);
    final isDigital = _selectedType == 'Billetera Digital';

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          widget.existing != null
              ? 'Editar Cuenta / Billetera'
              : 'Nueva Cuenta o Billetera Digital',
          style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 16),
        DropdownButtonFormField<String>(
          value: _selectedType,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Opción de Saldo / Tipo'),
          items: [
            'Billetera Digital',
            'Banco',
            'Efectivo',
            'Tarjeta de Crédito',
            'Ahorro',
            'Cooperativa'
          ].map((t) => DropdownMenuItem(value: t, child: Text(t))).toList(),
          onChanged: (v) => setState(() => _selectedType = v!),
        ),
        const SizedBox(height: 14),
        TextField(
          controller: _nameCtrl,
          decoration: InputDecoration(
            labelText: isDigital
                ? 'Nombre de la Billetera Digital'
                : 'Nombre de la Cuenta',
            hintText: isDigital
                ? 'Ej. Payphone, Deuna, Peigo...'
                : 'Ej. Banco Pichincha, Produbanco...',
          ),
        ),
        const SizedBox(height: 14),
        TextField(
          controller: _balanceCtrl,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(
            errorText: _balanceError,
            labelText: 'Saldo Disponible Actual (USD)',
            prefixIcon: const Icon(Icons.attach_money),
          ),
        ),
        const SizedBox(height: 22),
        Row(
          children: [
            Expanded(
              child: OutlinedButton(
                style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 14)),
                onPressed: () => Navigator.pop(context),
                child: const Text('Cancelar'),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              flex: 2,
              child: SaveButton(
                label: 'Guardar',
                onPressed: () async {
                  final name = _nameCtrl.text.trim();
                  final balance = parseAmount(_balanceCtrl.text);
                  if (name.isEmpty || user == null) return;
                  if (balance == null) {
                    setState(() => _balanceError = 'Escribe un saldo válido.');
                    return;
                  }
                  final existing = widget.existing;
                  final actions = ref.read(householdActionsProvider);
                  final saved = await runAction(
                    context,
                    () => existing == null
                        ? actions.addAccount(name, _selectedType, balance)
                        : actions.updateAccount(
                            existing,
                            name,
                            _selectedType,
                            _balanceCtrl.text == _initialBalance
                                ? null
                                : balance),
                  );
                  if (saved && context.mounted) Navigator.pop(context);
                },
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _AddRecurringBillForm extends ConsumerStatefulWidget {
  final RecurringBillModel? existing;
  final bool isIncome;
  const _AddRecurringBillForm({this.existing, this.isIncome = false});
  @override
  ConsumerState<_AddRecurringBillForm> createState() =>
      _AddRecurringBillFormState();
}

class _AddRecurringBillFormState extends ConsumerState<_AddRecurringBillForm> {
  late final _existing = widget.existing;
  late final _isIncome = _existing?.isIncome ?? widget.isIncome;
  late final _titleCtrl = TextEditingController(text: _existing?.title);
  late final _amountCtrl =
      TextEditingController(text: _existing?.amount.toStringAsFixed(2));
  late final _dueDayCtrl =
      TextEditingController(text: '${_existing?.dueDay ?? 10}');
  late String? _category = _existing?.category;
  late int _everyMonths = _existing?.everyMonths ?? 1;
  late int _dueMonth = (_existing?.everyMonths ?? 1) > 1
      ? _existing!.dueMonth
      : ref.read(todayProvider).month;

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(authSessionProvider);
    final categories =
        ref
        .watch(categoriesProvider)
        .where((c) => c.type == (_isIncome ? 1 : 2))
        .toList();
    if (!categories.any((c) => c.name == _category)) _category = null;
    _category ??= (categories
                .where((c) => c.name.startsWith(_isIncome ? 'Sueldo' : 'Servicios'))
                .firstOrNull ??
            categories.firstOrNull)
        ?.name;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
            _existing == null
                ? (_isIncome
                    ? 'Nuevo ingreso fijo'
                    : 'Nuevo pago fijo')
                : (_isIncome ? 'Editar ingreso fijo' : 'Editar pago fijo'),
            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
        const SizedBox(height: 14),
        TextField(
          controller: _titleCtrl,
          decoration: InputDecoration(
            labelText: _isIncome
                ? 'Concepto (Ej. Sueldo o pensión)'
                : 'Concepto (Ej. Internet, Arriendo, Seguro)',
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _amountCtrl,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: const InputDecoration(
            labelText: 'Monto de cada pago (USD)',
            prefixIcon: Icon(Icons.attach_money),
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _dueDayCtrl,
          keyboardType: TextInputType.number,
          decoration: InputDecoration(
            labelText: _isIncome
                ? 'Día del mes en que llega (1 al 31)'
                : 'Día de vencimiento del mes (1 al 31)',
            prefixIcon: const Icon(Icons.calendar_today),
          ),
        ),
        const SizedBox(height: 12),
        DropdownButtonFormField<int>(
          initialValue: _everyMonths,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Se repite'),
          items: [
            for (final n in RecurringBillModel.frequencies)
              DropdownMenuItem(value: n, child: Text(_frequencyName(n)))
          ],
          onChanged: (v) => setState(() => _everyMonths = v!),
        ),
        if (_everyMonths > 1) ...[
          const SizedBox(height: 12),
          DropdownButtonFormField<int>(
            initialValue: _dueMonth,
            isExpanded: true,
            decoration: InputDecoration(
                labelText: _everyMonths == 12
                    ? 'Mes'
                    : 'Uno de los meses en que toca'),
            items: [
              for (var m = 1; m <= 12; m++)
                DropdownMenuItem(value: m, child: Text(monthNames[m - 1]))
            ],
            onChanged: (v) => setState(() => _dueMonth = v!),
          ),
        ],
        const SizedBox(height: 12),
        DropdownButtonFormField<String>(
          initialValue: _category,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Categoría'),
          items: categories
              .map((c) => DropdownMenuItem(
                    value: c.name,
                    child: Text(c.name, overflow: TextOverflow.ellipsis),
                  ))
              .toList(),
          onChanged: (v) => setState(() => _category = v),
        ),
        const SizedBox(height: 22),
        Row(
          children: [
            Expanded(
              child: OutlinedButton(
                style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 14)),
                onPressed: () => Navigator.pop(context),
                child: const Text('Cancelar'),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              flex: 2,
              child: SaveButton(
                label: _isIncome ? 'Guardar ingreso fijo' : 'Guardar Pago Fijo',
                onPressed: () async {
                  final amt = parseAmount(_amountCtrl.text) ?? 0.0;
                  final day = (int.tryParse(_dueDayCtrl.text) ?? 10).clamp(1, 31);
                  if (_titleCtrl.text.trim().isEmpty ||
                      amt <= 0 ||
                      _category == null ||
                      user == null) return;
                  final title = _titleCtrl.text.trim();
                  final actions = ref.read(householdActionsProvider);
                  final saved = await runAction(
                    context,
                    () => _existing != null
                        ? actions.updateBill(_existing.copyWith(
                            title: title,
                            category: _category,
                            amount: amt,
                            dueDay: day,
                            everyMonths: _everyMonths,
                            dueMonth: _dueMonth))
                        : actions.addBill(RecurringBillModel(
                            id: newLocalId(),
                            title: title,
                            category: _category!,
                            amount: amt,
                            dueDay: day,
                            isIncome: _isIncome,
                            everyMonths: _everyMonths,
                            dueMonth: _dueMonth,
                          )),
                  );
                  if (saved && context.mounted) Navigator.pop(context);
                },
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _AddCategoryForm extends ConsumerStatefulWidget {
  final int defaultType;
  final CategoryModel? existing;
  const _AddCategoryForm({this.defaultType = 2, this.existing});

  @override
  ConsumerState<_AddCategoryForm> createState() => _AddCategoryFormState();
}

class _AddCategoryFormState extends ConsumerState<_AddCategoryForm> {
  static const _buckets = [
    'Necesidades (50%)',
    'Deseos / Estilo de Vida (30%)',
    'Ahorro / Deudas (20%)',
  ];

  late final _existing = widget.existing;
  late final _nameCtrl = TextEditingController(text: _existing?.name);
  late final _budgetCtrl = TextEditingController(
      text: _existing?.monthlyBudget.toStringAsFixed(2) ??
          (widget.defaultType == 2 ? '200' : '0'));
  late int _selectedType = _existing?.type ?? widget.defaultType;
  late String _selectedBucket = _buckets.firstWhere(
      (b) => b == _existing?.bucket503020,
      orElse: () => _buckets.first);
  String? _budgetError;

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(authSessionProvider);

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(_existing == null ? 'Nuevo rubro' : 'Editar rubro',
            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
        const SizedBox(height: 16),
        // Los movimientos ya anotados dependen del tipo, así que no cambia después.
        if (_existing == null) SegmentedButton<int>(
          segments: const [
            ButtonSegment(
                value: 2, label: Text('Gasto'), icon: Icon(Icons.trending_down)),
            ButtonSegment(
                value: 1, label: Text('Ingreso'), icon: Icon(Icons.trending_up)),
          ],
          selected: {_selectedType},
          onSelectionChanged: (s) => setState(() => _selectedType = s.first),
        ),
        const SizedBox(height: 14),
        TextField(
          controller: _nameCtrl,
          decoration: InputDecoration(
            labelText: _selectedType == 2
                ? 'Nombre del Rubro de Gasto'
                : 'Nombre del Rubro de Ingreso',
          ),
        ),
        if (_selectedType == 2) ...[
          const SizedBox(height: 14),
          TextField(
            controller: _budgetCtrl,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
              labelText: 'Presupuesto Mensual Tope (USD)',
              helperText: 'Escribe 0 para no poner tope.',
              errorText: _budgetError,
              prefixIcon: const Icon(Icons.attach_money),
            ),
          ),
          const SizedBox(height: 14),
          DropdownButtonFormField<String>(
            value: _selectedBucket,
            isExpanded: true,
            decoration:
                const InputDecoration(labelText: 'Clasificación Regla 50/30/20'),
            items: _buckets.map((b) => DropdownMenuItem(value: b, child: Text(b))).toList(),
            onChanged: (v) => setState(() => _selectedBucket = v!),
          ),
        ],
        const SizedBox(height: 22),
        Row(
          children: [
            Expanded(
              child: OutlinedButton(
                style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 14)),
                onPressed: () => Navigator.pop(context),
                child: const Text('Cancelar'),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              flex: 2,
              child: SaveButton(
                label: 'Guardar Rubro',
                onPressed: () async {
                  final name = _nameCtrl.text.trim();
                  if (name.isEmpty || user == null) return;
                  final budget =
                      _selectedType == 2 ? parseAmount(_budgetCtrl.text) : 0.0;
                  if (budget == null || budget < 0) {
                    setState(() => _budgetError = 'Escribe un monto válido.');
                    return;
                  }
                  final category = CategoryModel(
                    id: _existing?.id ?? newLocalId(),
                    name: name,
                    type: _selectedType,
                    monthlyBudget: budget,
                    bucket503020: _selectedBucket,
                  );
                  final actions = ref.read(householdActionsProvider);
                  final saved = await runAction(
                    context,
                    () => _existing != null
                        ? actions.updateCategory(_existing, category)
                        : actions.addCategory(category),
                  );
                  if (saved && context.mounted) Navigator.pop(context);
                },
              ),
            ),
          ],
        ),
      ],
    );
  }
}

// ============================================================================
// PESTAÑA 3: DIFERIDOS DE TARJETAS, METAS DE AHORRO Y COPILOTO 50/30/20
// ============================================================================
class CopilotCardsAndGoalsView extends ConsumerWidget {
  const CopilotCardsAndGoalsView({super.key});

  void _openAddInstallmentModal(BuildContext context) {
    showAdaptiveSheetOrDialog(
      context: context,
      child: const _AddInstallmentForm(),
    );
  }

  void _openAddGoalModal(BuildContext context) {
    showAdaptiveSheetOrDialog(
      context: context,
      child: const _AddGoalForm(),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final subTab = ref.watch(copilotSubTabProvider);
    final installments = ref.watch(installmentsProvider);
    final goals = ref.watch(savingsGoalsProvider);
    final currency = NumberFormat.currency(symbol: '\$', decimalDigits: 2);

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 104),
      children: [
        SegmentedButton<int>(
          segments: const [
            ButtonSegment(
              value: 0,
              icon: Icon(Icons.credit_score, size: 18),
              label: Text('Tarjetas y Diferidos'),
            ),
            ButtonSegment(
              value: 1,
              icon: Icon(Icons.savings_outlined, size: 18),
              label: Text('Metas de Ahorro'),
            ),
            ButtonSegment(
              value: 2,
              icon: Icon(Icons.auto_graph, size: 18),
              label: Text('Meses'),
            ),
          ],
          selected: {subTab},
          onSelectionChanged: (s) =>
              ref.read(copilotSubTabProvider.notifier).state = s.first,
        ),
        const SizedBox(height: 18),

        // SUB-VISTA 0: TARJETAS DE CRÉDITO Y DIFERIDOS
        if (subTab == 0) ...[
          Wrap(
            spacing: 10,
            runSpacing: 8,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              const Text('Mis Compras Diferidas y Tarjetas',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
              FilledButton.icon(
                onPressed: () => _openAddInstallmentModal(context),
                icon: const Icon(Icons.add_card, size: 18),
                label: const Text('+ Nuevo Diferido'),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (installments.isEmpty)
            Card(
              child: Padding(
                padding: EdgeInsets.all(20),
                child: Text(
                  'Aún no has registrado compras diferidas. Usa el botón "+ Nuevo Diferido" para llevar el control de tus cuotas y fechas de corte.',
                  style: TextStyle(fontSize: 12, color: context.scheme.onSurfaceVariant),
                ),
              ),
            ),
          ...installments.map((inst) {
            final progress =
                (inst.paidMonths / inst.totalMonths).clamp(0.0, 1.0);
            return Card(
              margin: const EdgeInsets.only(bottom: 12),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Text(
                              '${inst.cardName} • ${inst.description}',
                              style: const TextStyle(
                                  fontWeight: FontWeight.bold, fontSize: 15)),
                        ),
                        IconButton(
                          icon: Icon(Icons.delete_outline,
                              size: 18, color: context.scheme.error),
                          onPressed: () => runAction(context, () => ref.read(householdActionsProvider).deleteInstallment(inst)),
                        ),
                      ],
                    ),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        Chip(
                          visualDensity: VisualDensity.compact,
                          label: Text(
                              'Corte: Día ${inst.cutOffDay} | Pago: Día ${inst.paymentDueDay}',
                              style: const TextStyle(fontSize: 11)),
                        ),
                        Chip(
                          visualDensity: VisualDensity.compact,
                          label: Text(
                              'Cuota: ${currency.format(inst.nextQuota > 0 ? inst.nextQuota : inst.monthlyQuota)}/mes',
                              style: const TextStyle(fontSize: 11)),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    LinearProgressIndicator(value: progress, minHeight: 8),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 12,
                      runSpacing: 8,
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          'Pagadas: ${inst.paidMonths}/${inst.totalMonths} cuotas • Saldo restante: ${currency.format(inst.remainingBalance)}',
                          style: const TextStyle(fontSize: 13),
                        ),
                        if (inst.paidMonths < inst.totalMonths)
                          FilledButton.tonal(
                            onPressed: () =>
                                openInstallmentPayment(context, ref, inst),
                            child: const Text('Registrar Cuota Pagada'),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            );
          }),
        ],

        // SUB-VISTA 1: METAS DE AHORRO
        if (subTab == 1) ...[
          Wrap(
            spacing: 10,
            runSpacing: 8,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              const Text('Mis Metas de Ahorro',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
              FilledButton.icon(
                onPressed: () => _openAddGoalModal(context),
                icon: const Icon(Icons.add, size: 18),
                label: const Text('+ Nueva Meta'),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (goals.isEmpty)
            Card(
              child: Padding(
                padding: EdgeInsets.all(20),
                child: Text(
                  'Crea tu primera meta de ahorro (ej. Fondo de Emergencia, Vacaciones, Vehículo) pulsando "+ Nueva Meta".',
                  style: TextStyle(fontSize: 12, color: context.scheme.onSurfaceVariant),
                ),
              ),
            ),
          ...goals.map((g) {
            final pct =
                g.targetAmount > 0 ? (g.currentAmount / g.targetAmount).clamp(0.0, 1.0) : 0.0;
            return Card(
              margin: const EdgeInsets.only(bottom: 12),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Text(g.title,
                              style: const TextStyle(
                                  fontSize: 16, fontWeight: FontWeight.bold)),
                        ),
                        Chip(
                          visualDensity: VisualDensity.compact,
                          label: Text(g.deadline,
                              style: const TextStyle(fontSize: 11)),
                        ),
                        EditMenu(
                          onEdit: () => showAdaptiveSheetOrDialog(
                              context: context,
                              child: _AddGoalForm(existing: g)),
                          onDelete: () => runAction(context, () => ref.read(householdActionsProvider).deleteGoal(g)),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    LinearProgressIndicator(value: pct, minHeight: 9),
                    if (g.monthlyNeeded(DateTime.now()) case final needed?) ...[
                      const SizedBox(height: 8),
                      Text(
                          'Para llegar a tiempo, ahorra ${currency.format(needed)} al mes.',
                          style: const TextStyle(fontSize: 12)),
                    ],
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 12,
                      runSpacing: 8,
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                            'Ahorrado: ${currency.format(g.currentAmount)} de ${currency.format(g.targetAmount)} (${(pct * 100).toInt()}%)'),
                        FilledButton.tonalIcon(
                          onPressed: () => showAdaptiveSheetOrDialog(
                            context: context,
                            child: _GoalContributionForm(goal: g),
                          ),
                          icon: const Icon(Icons.add, size: 16),
                          label: const Text('Abonar'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            );
          }),
        ],

        // SUB-VISTA 2: MESES, COMPARACIÓN Y 50/30/20
        if (subTab == 2) const MonthReportView(),
      ],
    );
  }
}

class _AddInstallmentForm extends ConsumerStatefulWidget {
  const _AddInstallmentForm();
  @override
  ConsumerState<_AddInstallmentForm> createState() =>
      _AddInstallmentFormState();
}

class _AddInstallmentFormState extends ConsumerState<_AddInstallmentForm> {
  final _cardCtrl = TextEditingController();
  final _descCtrl = TextEditingController();
  final _totalCtrl = TextEditingController();
  final _monthsCtrl = TextEditingController(text: '12');
  final _cutOffCtrl = TextEditingController(text: '15');
  final _dueDayCtrl = TextEditingController(text: '2');

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(authSessionProvider);

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text('Registrar Nueva Compra Diferida',
            style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
        const SizedBox(height: 14),
        TextField(
          controller: _cardCtrl,
          decoration: const InputDecoration(
            labelText: 'Tarjeta de Crédito (Ej. Visa Pichincha, Diners)',
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _descCtrl,
          decoration: const InputDecoration(
            labelText: 'Descripción de la Compra',
          ),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _totalCtrl,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(
                  labelText: 'Monto Total (USD)',
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: TextField(
                controller: _monthsCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Plazo (Meses)',
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _cutOffCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Día de Corte (1-31)',
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: TextField(
                controller: _dueDayCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Día Máx. Pago (1-31)',
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 20),
        Row(
          children: [
            Expanded(
              child: OutlinedButton(
                style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 14)),
                onPressed: () => Navigator.pop(context),
                child: const Text('Cancelar'),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              flex: 2,
              child: SaveButton(
                label: 'Guardar Diferido',
                onPressed: () async {
                  final total = parseAmount(_totalCtrl.text) ?? 0.0;
                  final months = int.tryParse(_monthsCtrl.text) ?? 12;
                  if (_cardCtrl.text.trim().isEmpty ||
                      _descCtrl.text.trim().isEmpty ||
                      total <= 0 ||
                      months < 1 ||
                      user == null) return;
                  final saved = await runAction(
                    context,
                    () => ref.read(householdActionsProvider).addInstallment(CreditInstallmentModel(
                          id: newLocalId(),
                          cardName: _cardCtrl.text.trim(),
                          description: _descCtrl.text.trim(),
                          totalAmount: total,
                          totalMonths: months,
                          paidMonths: 0,
                          cutOffDay: (int.tryParse(_cutOffCtrl.text) ?? 15).clamp(1, 31),
                          paymentDueDay: (int.tryParse(_dueDayCtrl.text) ?? 2).clamp(1, 31),
                        )),
                  );
                  if (saved && context.mounted) Navigator.pop(context);
                },
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _AddGoalForm extends ConsumerStatefulWidget {
  final SavingsGoalModel? existing;
  const _AddGoalForm({this.existing});
  @override
  ConsumerState<_AddGoalForm> createState() => _AddGoalFormState();
}

class _AddGoalFormState extends ConsumerState<_AddGoalForm> {
  late final _existing = widget.existing;
  late final _titleCtrl = TextEditingController(text: _existing?.title);
  late final _targetCtrl =
      TextEditingController(text: _existing?.targetAmount.toStringAsFixed(2));
  late final _savedBefore = _existing?.currentAmount.toStringAsFixed(2) ?? '0';
  late final _initialCtrl = TextEditingController(text: _savedBefore);
  late DateTime _deadline =
      DateFormat('dd/MM/yyyy').tryParse(_existing?.deadline ?? '') ??
          DateTime.now().add(const Duration(days: 180));

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(authSessionProvider);

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(_existing == null ? 'Nueva Meta de Ahorro' : 'Editar meta',
            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
        const SizedBox(height: 14),
        TextField(
          controller: _titleCtrl,
          decoration: const InputDecoration(
            labelText: 'Nombre de la Meta (Ej. Fondo de Emergencia, Viaje)',
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _targetCtrl,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: const InputDecoration(
            labelText: 'Monto Objetivo (USD)',
            prefixIcon: Icon(Icons.attach_money),
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _initialCtrl,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: const InputDecoration(
            labelText: 'Ahorrado hasta hoy (USD)',
            prefixIcon: Icon(Icons.savings_outlined),
          ),
        ),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          onPressed: () async {
            final picked = await showDatePicker(
              context: context,
              initialDate: _deadline,
              firstDate: _deadline.isBefore(DateTime.now())
                  ? _deadline
                  : DateTime.now(),
              lastDate: DateTime.now().add(const Duration(days: 365 * 40)),
            );
            if (picked != null) setState(() => _deadline = picked);
          },
          icon: const Icon(Icons.event),
          label: Text('Fecha meta: ${DateFormat('dd/MM/yyyy').format(_deadline)}'),
        ),
        const SizedBox(height: 20),
        Row(
          children: [
            Expanded(
              child: OutlinedButton(
                style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 14)),
                onPressed: () => Navigator.pop(context),
                child: const Text('Cancelar'),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              flex: 2,
              child: SaveButton(
                label: 'Guardar Meta',
                onPressed: () async {
                  final target = parseAmount(_targetCtrl.text) ?? 0.0;
                  final title = _titleCtrl.text.trim();
                  final current = parseAmount(_initialCtrl.text) ?? 0.0;
                  if (title.isEmpty ||
                      target <= 0 ||
                      current < 0 ||
                      user == null) return;
                  final deadline = DateFormat('dd/MM/yyyy').format(_deadline);
                  final actions = ref.read(householdActionsProvider);
                  final saved = await runAction(
                    context,
                    () => _existing != null
                        ? actions.updateGoal(
                            _existing,
                            title,
                            target,
                            deadline,
                            _initialCtrl.text == _savedBefore ? null : current)
                        : actions.addGoal(SavingsGoalModel(
                            id: newLocalId(),
                            title: title,
                            targetAmount: target,
                            currentAmount: current,
                            deadline: deadline,
                          )),
                  );
                  if (saved && context.mounted) Navigator.pop(context);
                },
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// Pide de qué cuenta sale un pago, para que quede como gasto y baje el saldo.
class PayFromAccountForm extends ConsumerStatefulWidget {
  final String title;
  final double amount;
  final bool amountIsFixed;
  final String? suggestedCategory;
  final bool isIncome;
  final Widget? top;
  final Future<void> Function(String account, String category, double amount)
      onPay;

  const PayFromAccountForm({
    super.key,
    required this.title,
    required this.amount,
    this.amountIsFixed = false,
    this.suggestedCategory,
    this.isIncome = false,
    this.top,
    required this.onPay,
  });

  @override
  ConsumerState<PayFromAccountForm> createState() => _PayFromAccountFormState();
}

class _PayFromAccountFormState extends ConsumerState<PayFromAccountForm> {
  late final _amountCtrl =
      TextEditingController(
          text: widget.amount > 0 ? widget.amount.toStringAsFixed(2) : '');
  String? _account;
  String? _category;
  bool _saving = false;

  @override
  void dispose() {
    _amountCtrl.dispose();
    super.dispose();
  }

  Future<void> _pay() async {
    final user = ref.read(authSessionProvider);
    final amount =
        widget.amountIsFixed ? widget.amount : parseAmount(_amountCtrl.text);
    if (_saving ||
        user == null ||
        _account == null ||
        _category == null ||
        amount == null ||
        amount <= 0) return;
    setState(() => _saving = true);
    final saved = await runAction(
        context, () => widget.onPay(_account!, _category!, amount));
    if (!mounted) return;
    setState(() => _saving = false);
    if (saved) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final accounts = ref.watch(moneyAccountsProvider);
    final categories =
        ref
        .watch(categoriesProvider)
        .where((c) => c.type == (widget.isIncome ? 1 : 2))
        .toList();
    _account ??= accounts.firstOrNull?.name;
    _category ??= (categories
                .where((c) =>
                    widget.suggestedCategory != null &&
                    c.name.startsWith(widget.suggestedCategory!))
                .firstOrNull ??
            categories.firstOrNull)
        ?.name;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(widget.title,
            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
        const SizedBox(height: 14),
        if (widget.top != null) widget.top!,
        TextField(
          controller: _amountCtrl,
          enabled: !widget.amountIsFixed,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: const InputDecoration(
            labelText: 'Monto (USD)',
            prefixIcon: Icon(Icons.attach_money),
          ),
        ),
        const SizedBox(height: 12),
        DropdownButtonFormField<String>(
          initialValue: _account,
          isExpanded: true,
          decoration: InputDecoration(
              labelText: widget.isIncome ? 'Recibir en' : 'Pagar desde'),
          items: accounts
              .map((a) => DropdownMenuItem(
                    value: a.name,
                    child: Text('${a.name} (\$${a.balance.toStringAsFixed(2)})',
                        overflow: TextOverflow.ellipsis),
                  ))
              .toList(),
          onChanged: (v) => setState(() => _account = v),
        ),
        const SizedBox(height: 12),
        DropdownButtonFormField<String>(
          initialValue: _category,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Categoría'),
          items: categories
              .map((c) => DropdownMenuItem(
                    value: c.name,
                    child: Text(c.name, overflow: TextOverflow.ellipsis),
                  ))
              .toList(),
          onChanged: (v) => setState(() => _category = v),
        ),
        const SizedBox(height: 22),
        FilledButton(
          onPressed: _saving ? null : _pay,
          child: Text(widget.isIncome ? 'Registrar ingreso' : 'Registrar pago'),
        ),
      ],
    );
  }
}

class _GoalContributionForm extends ConsumerStatefulWidget {
  final SavingsGoalModel goal;
  const _GoalContributionForm({required this.goal});
  @override
  ConsumerState<_GoalContributionForm> createState() =>
      _GoalContributionFormState();
}

class _GoalContributionFormState extends ConsumerState<_GoalContributionForm> {
  final _amountCtrl = TextEditingController();

  @override
  void dispose() {
    _amountCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final user = ref.read(authSessionProvider);
    final amount = parseAmount(_amountCtrl.text) ?? 0.0;
    if (user == null || amount <= 0) return;
    final saved = await runAction(
        context,
        () => ref.read(householdActionsProvider)
            .contributeToGoal(widget.goal, amount));
    if (saved && mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Abonar a ${widget.goal.title}',
              style:
                  const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
          const SizedBox(height: 14),
          TextField(
            controller: _amountCtrl,
            autofocus: true,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(
              labelText: 'Monto (USD)',
              helperText: 'Marca el avance de la meta. No cambia tus saldos.',
              prefixIcon: Icon(Icons.attach_money),
            ),
          ),
          const SizedBox(height: 22),
          SaveButton(onPressed: _save, label: 'Guardar abono'),
        ],
      );
}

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
            child: ListTile(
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
      ],
    );
  }
}

// ============================================================================
// MODAL MANUAL (GASTO | INGRESO | RECARGAR BILLETERA / TRANSFERIR CON PERSISTENCIA)
// ============================================================================
class ManualTxFormModal extends ConsumerStatefulWidget {
  final int initialType;
  final TxItem? existing;
  const ManualTxFormModal({super.key, this.initialType = 2, this.existing});
  @override
  ConsumerState<ManualTxFormModal> createState() => _ManualTxFormModalState();
}

class _ManualTxFormModalState extends ConsumerState<ManualTxFormModal> {
  late final _existing = widget.existing;
  late final _amountCtrl =
      TextEditingController(text: _existing?.amount.toStringAsFixed(2));
  late final _descCtrl = TextEditingController(text: _existing?.description);
  late int _type = _existing?.type ?? widget.initialType;
  late String? _selectedCategory = _existing?.categoryName;
  late String? _selectedAccount = _existing?.accountName;
  late String? _destinationAccount = _existing?.destinationAccountName;
  late String? _selectedMember = _existing?.memberName;
  late DateTime _date = _existing?.date ?? DateTime.now();

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2000),
      lastDate: _date.isAfter(now) ? _date : now,
    );
    if (picked == null) return;
    setState(() => _date = DateTime(
        picked.year, picked.month, picked.day, _date.hour, _date.minute));
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(authSessionProvider);
    final members = ref.watch(householdMembersProvider);
    final accounts = ref.watch(moneyAccountsProvider);
    // Un movimiento viejo puede nombrar una cuenta, categoría o persona que ya se quitó.
    List<String> withOld(Iterable<String> names, String? old) =>
        {...names, if (old != null && old.isNotEmpty) old}.toList();
    final accountNames =
        withOld(accounts.map((a) => a.name), _existing?.accountName);
    final destinationNames =
        withOld(accounts.map((a) => a.name), _existing?.destinationAccountName);
    final memberNames =
        withOld(members.map((m) => m.name), _existing?.memberName);
    final categoryNames = withOld(
        ref
            .watch(categoriesProvider)
            .where((c) => c.type == (_type == 1 ? 1 : 2))
            .map((c) => c.name),
        _existing?.categoryName);
    String accountLabel(String name) {
      final account = accounts.where((a) => a.name == name).firstOrNull;
      return account == null
          ? name
          : '$name (\$${account.balance.toStringAsFixed(2)})';
    }

    if (_selectedAccount == null ||
        !accountNames.contains(_selectedAccount)) {
      _selectedAccount = accounts.isNotEmpty ? accounts.first.name : null;
    }
    if (_destinationAccount == null ||
        !destinationNames.contains(_destinationAccount) ||
        _destinationAccount == _selectedAccount) {
      final wallet =
          accounts.where((a) => a.type == 'Billetera Digital').firstOrNull;
      _destinationAccount =
          (wallet != null && wallet.name != _selectedAccount)
              ? wallet.name
              : (accounts.length > 1 ? accounts[1].name : _selectedAccount);
    }
    if (_selectedCategory == null ||
        !categoryNames.contains(_selectedCategory)) {
      _selectedCategory = categoryNames.firstOrNull;
    }
    if (_selectedMember == null ||
        !memberNames.contains(_selectedMember)) {
      _selectedMember =
          members.isNotEmpty ? members.first.name : (user?.fullName ?? 'Titular');
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          _existing != null
              ? (_type == 3
                  ? 'Editar transferencia'
                  : _type == 1
                      ? 'Editar ingreso'
                      : 'Editar gasto')
              : _type == 3
              ? 'Recargar Billetera / Transferir'
              : 'Registrar Movimiento Real',
          style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 14),
        // El tipo no cambia al editar. Para eso se elimina y se anota otra vez.
        if (_existing == null) SegmentedButton<int>(
          segments: const [
            ButtonSegment(value: 2, label: Text('Gasto')),
            ButtonSegment(value: 1, label: Text('Ingreso')),
            ButtonSegment(value: 3, label: Text('Transferir')),
          ],
          selected: {_type},
          onSelectionChanged: (v) => setState(() => _type = v.first),
        ),
        const SizedBox(height: 14),
        TextField(
          controller: _amountCtrl,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: const InputDecoration(
            labelText: 'Monto (USD)',
            prefixIcon: Icon(Icons.attach_money),
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _descCtrl,
          decoration: const InputDecoration(labelText: 'Descripción'),
        ),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          style: OutlinedButton.styleFrom(
              padding: const EdgeInsets.symmetric(vertical: 14)),
          onPressed: _pickDate,
          icon: const Icon(Icons.event, size: 18),
          label: Text(DateUtils.isSameDay(_date, DateTime.now())
              ? 'Fecha: hoy'
              : 'Fecha: ${DateFormat('dd/MM/yyyy').format(_date)}'),
        ),
        const SizedBox(height: 12),
        if (accountNames.isNotEmpty)
          DropdownButtonFormField<String>(
            value: _selectedAccount,
            isExpanded: true,
            decoration: InputDecoration(
              labelText:
                  _type == 3 ? 'Cuenta Origen' : 'Cuenta o Billetera Digital',
            ),
            items: accountNames
                .map((name) => DropdownMenuItem(
                      value: name,
                      child: Text(accountLabel(name),
                          overflow: TextOverflow.ellipsis),
                    ))
                .toList(),
            onChanged: (v) => setState(() => _selectedAccount = v),
          ),
        const SizedBox(height: 12),
        if (_type == 3 && destinationNames.isNotEmpty)
          DropdownButtonFormField<String>(
            value: _destinationAccount,
            isExpanded: true,
            decoration:
                const InputDecoration(labelText: 'Cuenta o Billetera Destino'),
            items: destinationNames
                .map((name) => DropdownMenuItem(
                      value: name,
                      child: Text(accountLabel(name),
                          overflow: TextOverflow.ellipsis),
                    ))
                .toList(),
            onChanged: (v) => setState(() => _destinationAccount = v),
          )
        else if (categoryNames.isNotEmpty)
          DropdownButtonFormField<String>(
            value: _selectedCategory,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Categoría'),
            items: categoryNames
                .map((name) => DropdownMenuItem(
                      value: name,
                      child: Text(name, overflow: TextOverflow.ellipsis),
                    ))
                .toList(),
            onChanged: (v) => setState(() => _selectedCategory = v),
          ),
        if (!AppConfig.isShared && memberNames.length > 1) ...[
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            value: _selectedMember,
            isExpanded: true,
            decoration:
                const InputDecoration(labelText: 'Registrado por Integrante'),
            items: memberNames
                .map((name) => DropdownMenuItem(value: name, child: Text(name)))
                .toList(),
            onChanged: (v) => setState(() => _selectedMember = v),
          ),
        ],
        const SizedBox(height: 22),
        Row(
          children: [
            Expanded(
              child: OutlinedButton(
                style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 14)),
                onPressed: () => Navigator.pop(context),
                child: const Text('Cancelar'),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              flex: 2,
              child: SaveButton(
                label: 'Guardar',
                onPressed: () async {
                  final amt = parseAmount(_amountCtrl.text) ?? 0;
                  final description = _descCtrl.text.trim();
                  final isTransfer = _type == 3;
                  if (amt <= 0 || _selectedAccount == null || user == null) {
                    return;
                  }
                  if (isTransfer
                      ? _destinationAccount == null ||
                          _destinationAccount == _selectedAccount
                      : _selectedCategory == null) return;
                  final movement = TxItem(
                    id: _existing?.id ?? newLocalId(),
                    description: description.isNotEmpty
                        ? description
                        : isTransfer
                            ? 'Transferencia'
                            : _selectedCategory!,
                    amount: amt,
                    type: _type,
                    categoryName:
                        isTransfer ? 'Transferencia' : _selectedCategory!,
                    accountName: _selectedAccount!,
                    destinationAccountName:
                        isTransfer ? _destinationAccount : null,
                    memberName: _selectedMember ?? user.fullName,
                    memberId: _existing?.memberId,
                    date: _date,
                    billId: _existing?.billId,
                    installmentId: _existing?.installmentId,
                  );
                  final actions = ref.read(householdActionsProvider);
                  final saved = await runAction(
                    context,
                    () => _existing != null
                        ? actions.updateMovement(_existing, movement)
                        : actions.addMovement(movement),
                  );
                  if (saved && context.mounted) Navigator.pop(context);
                },
              ),
            ),
          ],
        ),
      ],
    );
  }
}
