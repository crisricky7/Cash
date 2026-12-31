import 'package:flutter/material.dart';

/// Colores con un significado propio, que el [ColorScheme] no cubre.
class CashColors extends ThemeExtension<CashColors> {
  /// Texto e iconos de cada tipo de movimiento.
  final Color income, expense, transfer;

  /// Barras de los gráficos. Se distinguen también con daltonismo.
  final Color incomeBar, expenseBar;

  /// Algo terminado, y algo que espera o pide atención.
  final Color done, waiting, waitingContainer;

  /// Fondos de las tarjetas de tareas en la pantalla de hijos/as.
  final List<Color> choreCards;

  const CashColors({
    required this.income,
    required this.expense,
    required this.transfer,
    required this.incomeBar,
    required this.expenseBar,
    required this.done,
    required this.waiting,
    required this.waitingContainer,
    required this.choreCards,
  });

  static const light = CashColors(
    income: Color(0xFF4A672C),
    expense: Color(0xFFA23B48),
    transfer: Color(0xFF6A5A86),
    incomeBar: Color(0xFF0B84A5),
    expenseBar: Color(0xFFDB6B3F),
    done: Color(0xFF4A672C),
    waiting: Color(0xFF8F5200),
    waitingContainer: Color(0xFFFFE3B8),
    choreCards: [
      Color(0xFFD8F3E3), // menta
      Color(0xFFD9ECFF), // cielo
      Color(0xFFFFE1D3), // durazno
      Color(0xFFEBE1FF), // lavanda
    ],
  );

  static const dark = CashColors(
    income: Color(0xFFB7D491),
    expense: Color(0xFFFFB2B8),
    transfer: Color(0xFFD3C1F0),
    incomeBar: Color(0xFF1F9FAB),
    expenseBar: Color(0xFFD8683C),
    done: Color(0xFFB7D491),
    waiting: Color(0xFFFFBE6B),
    waitingContainer: Color(0xFF5A3A0C),
    choreCards: [
      Color(0xFF204638),
      Color(0xFF213F5C),
      Color(0xFF5A3527),
      Color(0xFF443663),
    ],
  );

  @override
  CashColors copyWith() => this;

  // Al cambiar de tema, los colores pasan de uno a otro a mitad de la animación.
  @override
  CashColors lerp(CashColors? other, double t) =>
      other == null || t < 0.5 ? this : other;
}

extension CashThemeContext on BuildContext {
  ColorScheme get scheme => Theme.of(this).colorScheme;
  CashColors get cashColors =>
      Theme.of(this).extension<CashColors>() ??
      (scheme.brightness == Brightness.light
          ? CashColors.light
          : CashColors.dark);
}

/// Blanco y roble, para las personas adultas.
ThemeData adultTheme(Brightness brightness) => brightness == Brightness.light
    ? _theme(
        ColorScheme.fromSeed(
          seedColor: const Color(0xFF8A6239),
          primary: const Color(0xFF86602F),
          onPrimary: Colors.white,
          primaryContainer: const Color(0xFFECD9B8),
          onPrimaryContainer: const Color(0xFF33240F),
          secondaryContainer: const Color(0xFFF1E5CF),
          onSecondaryContainer: const Color(0xFF3A2B14),
          error: const Color(0xFFA23B48),
          surface: const Color(0xFFFFFFFF),
          onSurface: const Color(0xFF2B2620),
          onSurfaceVariant: const Color(0xFF62584B),
          outline: const Color(0xFF877B6B),
          outlineVariant: const Color(0xFFE5DBCB),
          surfaceContainerLow: const Color(0xFFFBF8F2),
          surfaceContainer: const Color(0xFFF7F1E6),
          surfaceContainerHigh: const Color(0xFFFFFFFF),
          surfaceContainerHighest: const Color(0xFFEFE6D7),
        ),
        CashColors.light)
    : _theme(
        ColorScheme.fromSeed(
          seedColor: const Color(0xFF8A6239),
          brightness: Brightness.dark,
          primary: const Color(0xFFE3C08D),
          onPrimary: const Color(0xFF402B0B),
          primaryContainer: const Color(0xFF5E4524),
          onPrimaryContainer: const Color(0xFFFAE6C6),
          secondaryContainer: const Color(0xFF4B3C24),
          onSecondaryContainer: const Color(0xFFF3E2C4),
          error: const Color(0xFFFFB2B8),
          surface: const Color(0xFF1C1916),
          onSurface: const Color(0xFFEFE8DD),
          onSurfaceVariant: const Color(0xFFCFC4B4),
          outline: const Color(0xFF998D7C),
          outlineVariant: const Color(0xFF4B4338),
          surfaceContainerLow: const Color(0xFF28231E),
          surfaceContainer: const Color(0xFF2C2721),
          surfaceContainerHigh: const Color(0xFF332D26),
          surfaceContainerHighest: const Color(0xFF403930),
        ),
        CashColors.dark);

/// Pasteles alegres sobre fondos suaves, para la pantalla de hijos/as.
ThemeData kidsTheme(Brightness brightness) => brightness == Brightness.light
    ? _theme(
        ColorScheme.fromSeed(
          seedColor: const Color(0xFF5B4BB0),
          primary: const Color(0xFF5B4BB0),
          onPrimary: Colors.white,
          primaryContainer: const Color(0xFFFFE394),
          onPrimaryContainer: const Color(0xFF3B2E05),
          error: const Color(0xFFA23B48),
          surface: const Color(0xFFF4FAFF),
          onSurface: const Color(0xFF272441),
          onSurfaceVariant: const Color(0xFF524E6E),
          outlineVariant: const Color(0xFFD5D9EE),
          surfaceContainerLow: Colors.white,
        ),
        CashColors.light)
    : _theme(
        ColorScheme.fromSeed(
          seedColor: const Color(0xFF5B4BB0),
          brightness: Brightness.dark,
          primary: const Color(0xFFCDC2FF),
          onPrimary: const Color(0xFF2E2170),
          primaryContainer: const Color(0xFF5C4A12),
          onPrimaryContainer: const Color(0xFFFFEBB0),
          error: const Color(0xFFFFB2B8),
          surface: const Color(0xFF181A2B),
          onSurface: const Color(0xFFE9E6FA),
          onSurfaceVariant: const Color(0xFFCBC7E2),
          outlineVariant: const Color(0xFF45456A),
          surfaceContainerLow: const Color(0xFF23253B),
        ),
        CashColors.dark);

ThemeData _theme(ColorScheme scheme, CashColors colors) {
  final theme = ThemeData(
    colorScheme: scheme,
    scaffoldBackgroundColor: scheme.surface,
    extensions: [colors],
    inputDecorationTheme: InputDecorationTheme(
      filled: scheme.brightness == Brightness.light,
      fillColor: Colors.white,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
    ),
  );
  // Un título más pequeño y más ancho que el normal, para que una palabra larga quepa con letra grande.
  return theme.copyWith(
    dialogTheme: DialogThemeData(
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      constraints: const BoxConstraints(minWidth: 280, maxWidth: 560),
      titleTextStyle: theme.textTheme.titleLarge!
          .copyWith(fontSize: 18, fontWeight: FontWeight.bold),
    ),
  );
}
