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
import 'language.dart';
import 'providers.dart';
import 'reminders.dart';
import 'storage.dart';
import 'theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  globalPrefs = await SharedPreferences.getInstance();
  await chooseFirstLanguage(
      WidgetsBinding.instance.platformDispatcher.locale);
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
    final language = ref.watch(languageProvider);
    final theme = childDevice != null ? kidsTheme : adultTheme;

    return MaterialApp(
      // Al cambiar de idioma, todas las pantallas se dibujan de nuevo.
      key: ValueKey(language),
      title: tr('{} · Control de Gastos Personal y Familiar', [appName]),
      debugShowCheckedModeBanner: false,
      locale: language.locale,
      supportedLocales: [for (final l in Language.values) l.locale],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      themeMode: isDark ? ThemeMode.dark : ThemeMode.light,
      theme: theme(Brightness.light),
      darkTheme: theme(Brightness.dark),
      home: childDevice != null ? ChildHome(device: childDevice) : session == null ? const RealAuthScreen() : const HouseholdSync(child: CompleteHomeShell()),
    );
  }
}
