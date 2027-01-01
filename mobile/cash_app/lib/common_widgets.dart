import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import 'language.dart';
import 'providers.dart';
import 'theme.dart';

/// Explica la espera cuando el servidor tarda. No ocupa espacio el resto del tiempo.
class SlowServerNote extends ConsumerWidget {
  const SlowServerNote({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(slowServerProvider)) return const SizedBox.shrink();
    return Semantics(
      container: true,
      liveRegion: true,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Text(
          tr('Esperando al servidor. Si nadie lo usaba, tarda cerca de un minuto en despertar.'),
          textAlign: TextAlign.center,
        ),
      ),
    );
  }
}

/// La hora elegida, en minutos desde la medianoche. Es [minute] si se cancela.
Future<int> pickHour(BuildContext context, int minute) async {
  final picked = await showTimePicker(
    context: context,
    initialTime: TimeOfDay(hour: minute ~/ 60 % 24, minute: minute % 60),
    builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
        child: child!),
  );
  return picked == null ? minute : picked.hour * 60 + picked.minute;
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
        // Tocar fuera con el teclado abierto solo lo cierra, para no perder lo escrito.
        return PopScope(
          canPop: bottomInset == 0,
          onPopInvokedWithResult: (closed, _) {
            if (!closed) FocusManager.instance.primaryFocus?.unfocus();
          },
          child: Padding(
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
          ),
        );
      },
    );
  }
}

class EditMenu extends StatelessWidget {
  final VoidCallback onEdit;
  final VoidCallback? onDelete; // Null si no se puede eliminar
  const EditMenu({super.key, required this.onEdit, required this.onDelete});

  @override
  Widget build(BuildContext context) => PopupMenuButton<VoidCallback>(
        tooltip: tr('Opciones'),
        onSelected: (action) => action(),
        itemBuilder: (_) => [
          PopupMenuItem(value: onEdit, child: Text(tr('Editar'))),
          PopupMenuItem(
              value: onDelete,
              enabled: onDelete != null,
              child: Text(tr('Eliminar'))),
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

/// Whether the letters chosen on the phone are so large that a row needs more than one line.
bool hasLargeText(BuildContext context) =>
    MediaQuery.textScalerOf(context).scale(14) > 14 * 1.4;

/// The options of a [SegmentedButton] go one below the other when the letters are large.
Axis segmentDirection(BuildContext context) =>
    hasLargeText(context) ? Axis.vertical : Axis.horizontal;

/// A [ListTile] that puts [trailing] below the text when the letters are large, so that the text keeps its width.
class ItemTile extends StatelessWidget {
  final Widget leading, title;
  final Widget? subtitle, trailing;
  final VoidCallback? onTap;
  final bool dense;
  final EdgeInsets? contentPadding;

  const ItemTile({
    super.key,
    required this.leading,
    required this.title,
    this.subtitle,
    this.trailing,
    this.onTap,
    this.dense = false,
    this.contentPadding,
  });

  @override
  Widget build(BuildContext context) {
    final below = hasLargeText(context);
    return ListTile(
      onTap: onTap,
      dense: dense,
      contentPadding: contentPadding,
      leading: leading,
      title: title,
      subtitle: below && trailing != null
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [if (subtitle != null) subtitle!, trailing!])
          : subtitle,
      trailing: below ? null : trailing,
    );
  }
}

/// "Cancelar" next to the button that saves a form, or below it when the letters are large.
class FormButtons extends StatelessWidget {
  final Widget save;
  const FormButtons({super.key, required this.save});

  @override
  Widget build(BuildContext context) {
    final cancel = OutlinedButton(
      style: OutlinedButton.styleFrom(
          padding: const EdgeInsets.symmetric(vertical: 14)),
      onPressed: () => Navigator.pop(context),
      child: Text(tr('Cancelar')),
    );
    if (hasLargeText(context)) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [save, const SizedBox(height: 8), cancel],
      );
    }
    return Row(
      children: [
        Expanded(child: cancel),
        const SizedBox(width: 12),
        Expanded(flex: 2, child: save),
      ],
    );
  }
}

/// La primera letra de un nombre. Un emoji ocupa varias posiciones, y Android no puede mostrar solo una.
String initialOf(String name) => name.characters.first.toUpperCase();

/// El día de un movimiento, que no puede ser futuro. Conserva la hora.
class DateButton extends StatelessWidget {
  final DateTime date;
  final ValueChanged<DateTime> onChanged;
  const DateButton({super.key, required this.date, required this.onChanged});

  Future<void> _pick(BuildContext context) async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: date,
      firstDate: DateTime(2000),
      lastDate: date.isAfter(now) ? date : now,
    );
    if (picked == null) return;
    onChanged(DateTime(
        picked.year, picked.month, picked.day, date.hour, date.minute));
  }

  @override
  Widget build(BuildContext context) => OutlinedButton.icon(
        style: OutlinedButton.styleFrom(
            padding: const EdgeInsets.symmetric(vertical: 14)),
        onPressed: () => _pick(context),
        icon: const Icon(Icons.event, size: 18),
        label: Text(DateUtils.isSameDay(date, DateTime.now())
            ? tr('Fecha: hoy')
            : tr('Fecha: {}', [DateFormat('dd/MM/yyyy').format(date)])),
      );
}
