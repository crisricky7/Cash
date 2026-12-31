import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'language.dart';

/// Elige el idioma de la app en este dispositivo. El título está en los dos, para quien solo entiende uno.
class LanguageCard extends ConsumerWidget {
  const LanguageCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => Card(
        margin: const EdgeInsets.only(top: 16),
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text('Idioma / Language',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
              const SizedBox(height: 12),
              SegmentedButton<Language>(
                segments: [
                  for (final language in Language.values)
                    ButtonSegment(value: language, label: Text(language.label))
                ],
                selected: {ref.watch(languageProvider)},
                onSelectionChanged: (chosen) =>
                    ref.read(languageProvider.notifier).choose(chosen.single),
              ),
            ],
          ),
        ),
      );
}

/// Antes de entrar, un botón con el nombre del otro idioma.
class OtherLanguageButton extends ConsumerWidget {
  /// Cambiar de idioma dibuja todo de nuevo, así que espera a lo que esté en marcha.
  final bool enabled;
  const OtherLanguageButton({super.key, this.enabled = true});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final other = ref.watch(languageProvider).other;
    return TextButton.icon(
      onPressed: enabled
          ? () => ref.read(languageProvider.notifier).choose(other)
          : null,
      icon: const Icon(Icons.translate, size: 18),
      label: Text(other.label),
    );
  }
}
