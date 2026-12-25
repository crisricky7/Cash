import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app_name.dart';
import 'auth_screen.dart';
import 'chores.dart';
import 'chores_view.dart';
import 'home_shell.dart';
import 'providers.dart';
import 'reminders.dart';
import 'storage.dart';
import 'theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  globalPrefs = await SharedPreferences.getInstance();
  await CashStorageEngine.migratePlainTextPasswords();
  runApp(const ProviderScope(child: CashApp()));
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
