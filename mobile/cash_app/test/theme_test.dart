import 'dart:math';

import 'package:cash_app/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

double _contrast(Color a, Color b) {
  final x = a.computeLuminance(), y = b.computeLuminance();
  return (max(x, y) + 0.05) / (min(x, y) + 0.05);
}

void main() {
  for (final (name, theme) in [('adult', adultTheme), ('kids', kidsTheme)]) {
    for (final brightness in Brightness.values) {
      test('$name ${brightness.name}: text can be read on its background', () {
        final data = theme(brightness);
        final s = data.colorScheme;
        final c = data.extension<CashColors>()!;
        final card = s.surfaceContainerLow;
        final pairs = {
          'primary button': (s.onPrimary, s.primary),
          'secondary button': (s.onSecondaryContainer, s.secondaryContainer),
          'error': (s.onErrorContainer, s.errorContainer),
          for (final MapEntry(key: place, value: background) in {
            'page': s.surface,
            'card': card,
            'main card': s.primaryContainer,
          }.entries) ...{
            'text on $place': (s.onSurface, background),
            'secondary text on $place': (s.onSurfaceVariant, background),
            'income on $place': (c.income, background),
            'expense on $place': (c.expense, background),
          },
          'link on card': (s.primary, card),
          'transfer on card': (c.transfer, card),
          'waiting on card': (c.waiting, card),
          'waiting on its background': (c.waiting, c.waitingContainer),
          for (final (i, tint) in c.choreCards.indexed) ...{
            'title on chore card $i': (s.onSurface, tint),
            'subtitle on chore card $i': (s.onSurfaceVariant, tint),
            'waiting on chore card $i': (c.waiting, tint),
            'done on chore card $i': (c.done, tint),
          },
        };
        final unreadable = {
          for (final MapEntry(:key, value: (text, background)) in pairs.entries)
            if (_contrast(text, background) < 4.5)
              key: _contrast(text, background).toStringAsFixed(2)
        };
        expect(unreadable, isEmpty);
      });
    }
  }
}
