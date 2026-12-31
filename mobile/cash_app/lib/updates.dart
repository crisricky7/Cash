import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import 'api_client.dart';
import 'app_name.dart';
import 'device_lock.dart';
import 'language.dart';
import 'providers.dart';
import 'storage.dart';

/// La app de Android se descarga de GitHub, no de una tienda, así que no se actualiza sola. Aquí se mira si hay otra más nueva.

const _latestRelease =
    'https://api.github.com/repos/crisricky7/cash/releases/latest';

/// El número de la última versión publicada. Las etiquetas son como v2.0.0-39.
Future<int> fetchLatestBuild([String url = _latestRelease]) async {
  final dio = Dio(BaseOptions(
      connectTimeout: const Duration(seconds: 10),
      receiveTimeout: const Duration(seconds: 10)));
  try {
    final release = (await dio.get<Map<String, dynamic>>(url)).data!;
    return int.parse((release['tag_name'] as String).split('-').last);
  } finally {
    dio.close();
  }
}

/// El número de esta versión. Vale 0 si no es la app de Android publicada: entonces no se busca otra.
final installedBuildProvider =
    Provider<int>((_) => const int.fromEnvironment('CASH_BUILD'));

final latestBuildProvider =
    Provider<Future<int> Function()>((_) => fetchLatestBuild);

/// El número de la versión nueva, si la hay. Se mira al abrir la app y una vez al día.
final newVersionProvider = FutureProvider<int?>((ref) async {
  final installed = ref.watch(installedBuildProvider);
  if (installed == 0) return null;
  ref.watch(todayProvider);
  final latest = await ref.watch(latestBuildProvider)();
  return latest > installed ? latest : null;
});

const _skippedKey = 'cash_skipped_version';

/// La última versión a la que la persona dijo "Ahora no".
final skippedVersionProvider =
    StateProvider<int>((_) => globalPrefs.getInt(_skippedKey) ?? 0);

/// La versión que sirve para actualizar esta: con bloqueo o sin él.
String get androidDownload =>
    '$androidDownloads/${DeviceLock.isSupported && !kIsWeb ? 'casmy-ninos' : 'casmy'}.apk';

/// Abre [address] en el navegador. Si no se puede, copia el enlace.
Future<void> openLink(BuildContext context, String address) async {
  final messenger = ScaffoldMessenger.of(context);
  try {
    if (await launchUrl(Uri.parse(address),
        mode: LaunchMode.externalApplication)) {
      return;
    }
  } on PlatformException {
    // No hay un navegador que lo abra.
  }
  await Clipboard.setData(ClipboardData(text: address));
  messenger.showSnackBar(SnackBar(
      content: Text(
          tr('No se pudo abrir el navegador. Copiamos el enlace para que lo pegues en él.'))));
}

/// Avisa en "Hoy" de una versión nueva, hasta que se instale o la persona diga que no.
class NewVersionCard extends ConsumerWidget {
  const NewVersionCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final version = ref.watch(newVersionProvider).valueOrNull;
    if (version == null || version <= ref.watch(skippedVersionProvider)) {
      return const SizedBox.shrink();
    }
    return Card(
      margin: const EdgeInsets.only(bottom: 16),
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(tr('Hay una versión nueva de {}', [appName]),
                style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
            const SizedBox(height: 6),
            Text(
                tr('Descárgala, ábrela e instálala encima de esta. Tus datos se quedan.')),
            const SizedBox(height: 12),
            FilledButton(
                onPressed: () => openLink(context, androidDownload),
                child: Text(tr('Descargar'))),
            const SizedBox(height: 6),
            TextButton(
                onPressed: () {
                  globalPrefs.setInt(_skippedKey, version);
                  ref.read(skippedVersionProvider.notifier).state = version;
                },
                child: Text(tr('Ahora no'))),
          ],
        ),
      ),
    );
  }
}

/// En la web, dónde se descarga la app de Android. En esa app, qué versión es y si hay otra.
class AndroidAppCard extends ConsumerWidget {
  const AndroidAppCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final installed = ref.watch(installedBuildProvider);
    // Un iPhone o un iPad no la pueden instalar.
    final onWeb = kIsWeb && defaultTargetPlatform != TargetPlatform.iOS;
    if (installed == 0 && !onWeb) return const SizedBox.shrink();
    final latest = ref.watch(newVersionProvider);
    final canDownload = onWeb || latest.valueOrNull != null;
    return Card(
      margin: const EdgeInsets.only(top: 16),
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(onWeb ? tr('{} en tu teléfono Android', [appName]) : tr('Versión {}', [installed]),
                style:
                    const TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
            const SizedBox(height: 6),
            Text(onWeb
                ? tr('La app te avisa antes de cada pago. {}', [AppConfig.isShared ? tr('Entra con el mismo correo y la misma contraseña.') : tr('Los datos de este navegador no pasan solos: guarda una copia aquí y restáurala en el teléfono.')])
                : latest.when(
                    data: (version) => version == null
                        ? tr('Es la última.')
                        : tr('Ya está la {}. Instálala encima de esta: tus datos se quedan.', [version]),
                    error: (_, __) => tr('No se pudo ver si hay otra más nueva.'),
                    loading: () => tr('Buscando si hay otra más nueva...'))),
            if (canDownload) ...[
              const SizedBox(height: 12),
              FilledButton.tonal(
                  onPressed: () => openLink(context, androidDownload),
                  child: Text(tr('Descargar'))),
              const SizedBox(height: 6),
              TextButton(
                  onPressed: () => Clipboard.setData(
                      ClipboardData(text: androidDownload)),
                  child: Text(tr('Copiar enlace'))),
            ],
          ],
        ),
      ),
    );
  }
}
