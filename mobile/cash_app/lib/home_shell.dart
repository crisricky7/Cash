import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'account_dialogs.dart';
import 'api_client.dart';
import 'app_name.dart';
import 'browser.dart' if (dart.library.js_interop) 'browser_web.dart';
import 'chores.dart';
import 'chores_view.dart';
import 'common_widgets.dart';
import 'copilot_view.dart';
import 'family_view.dart';
import 'household_actions.dart';
import 'invoice_view.dart';
import 'language.dart';
import 'movement_form.dart';
import 'providers.dart';
import 'theme.dart';
import 'today_view.dart';
import 'wallets_view.dart';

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
    _readLostPhoto();
    keepBrowserData();
    if (!AppConfig.isShared) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _start();
    });
  }

  Future<void> _readLostPhoto() async {
    final photo = await photoTakenWhileClosed();
    if (photo != null && mounted) await openInvoice(context, photo: photo);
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
                              ? tr('{} • Modo Familiar ({} miembros)', [session?.fullName, members.length])
                              : tr('{} • Modo Personal', [session?.fullName]),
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
                  tooltip: tr('Actualizar'),
                  icon: const Icon(Icons.refresh),
                  onPressed: sync.loading
                      ? null
                      : ref.read(householdActionsProvider).refresh,
                ),
              IconButton(
                tooltip: tr('Anotar una factura'),
                icon: const Icon(Icons.document_scanner_outlined),
                onPressed: () => openInvoice(context),
              ),
              IconButton(
                tooltip: isDark ? tr('Modo Claro') : tr('Modo Oscuro'),
                icon: Icon(isDark ? Icons.light_mode : Icons.dark_mode),
                onPressed: () =>
                    ref.read(isDarkModeProvider.notifier).toggle(),
              ),
              IconButton(
                tooltip: tr('Cerrar sesión'),
                icon: const Icon(Icons.logout),
                onPressed: () async {
                  if (sync.pending > 0 &&
                      !await confirmAction(context,
                          title: tr('Cerrar sesión'),
                          message:
                              tr('Tienes {} movimientos por enviar. Se quedan en este dispositivo y se envían cuando vuelvas a entrar aquí con tu cuenta.', [sync.pending]),
                          action: tr('Cerrar sesión'))) {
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
                    NavigationRailDestination(
                      icon: const Icon(Icons.wb_sunny_outlined),
                      selectedIcon: const Icon(Icons.wb_sunny),
                      label: Text(tr('Hoy')),
                    ),
                    NavigationRailDestination(
                      icon: const Icon(Icons.account_balance_wallet_outlined),
                      selectedIcon: const Icon(Icons.account_balance_wallet),
                      label: Text(tr('Billeteras & Rubros')),
                    ),
                    NavigationRailDestination(
                      icon: const Icon(Icons.insights_outlined),
                      selectedIcon: const Icon(Icons.insights),
                      label: Text(tr('Diferidos, Metas & 50/30/20')),
                    ),
                    NavigationRailDestination(
                      icon: const Icon(Icons.group_add_outlined),
                      selectedIcon: const Icon(Icons.group_add),
                      label: Text(tr('Familia')),
                    ),
                    NavigationRailDestination(
                      icon: Badge.count(count: waiting, isLabelVisible: waiting > 0, child: const Icon(Icons.task_alt)),
                      label: Text(tr('Tareas')),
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
                        const SlowServerNote(),
                        if (sync.error != null)
                          MaterialBanner(
                            content: Text(sync.pending == 0
                                ? trFilled(sync.error!)
                                : tr('{} Movimientos por enviar: {}.', [trFilled(sync.error!), sync.pending])),
                            actions: [
                              TextButton(
                                onPressed:
                                    ref.read(householdActionsProvider).refresh,
                                child: Text(tr('Reintentar')),
                              ),
                            ],
                          ),
                        Expanded(
                          child: AppConfig.isShared && !sync.loadedOnce
                              ? Center(
                                  child: Text(sync.error == null
                                      ? tr('Cargando los datos de tu hogar...')
                                      : tr('Todavía no se cargaron tus datos.')))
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
                    NavigationDestination(
                        icon: const Icon(Icons.wb_sunny_outlined), label: tr('Hoy')),
                    NavigationDestination(
                        icon: const Icon(Icons.account_balance_wallet_outlined),
                        label: tr('Billeteras')),
                    NavigationDestination(
                        icon: const Icon(Icons.insights_outlined), label: tr('Copiloto')),
                    NavigationDestination(
                        icon: const Icon(Icons.group_add_outlined),
                        label: tr('Familia')),
                    NavigationDestination(
                        icon: Badge.count(count: waiting, isLabelVisible: waiting > 0, child: const Icon(Icons.task_alt)),
                        label: tr('Tareas')),
                  ],
                ),
          floatingActionButton: (AppConfig.isShared && !sync.loadedOnce) || pages[navIdx] is ChoresView
              ? null
              : FloatingActionButton.extended(
            onPressed: () => _openManualForm(context),
            icon: const Icon(Icons.add),
            label: Text(tr('Registrar')),
          ),
        );
      },
    );
  }
}
