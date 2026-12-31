import 'dart:convert';
import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:text_reader/text_reader.dart';

import 'bank_statement.dart';
import 'common_widgets.dart';
import 'household_actions.dart';
import 'language.dart';
import 'models.dart';
import 'money.dart';
import 'providers.dart';
import 'receipt.dart';
import 'theme.dart';

// ============================================================================
// FACTURAS: DESDE UNA FOTO, DESDE EL XML DEL SRI O A MANO
// ============================================================================
Future<void> openInvoice(BuildContext context, {XFile? photo}) =>
    showAdaptiveSheetOrDialog(
        context: context, child: InvoiceForm(photo: photo));

/// Android puede cerrar la app para darle memoria a la cámara. Esta es la foto que se tomó mientras tanto.
Future<XFile?> photoTakenWhileClosed() async {
  if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return null;
  try {
    return (await ImagePicker().retrieveLostData()).file;
  } on Exception {
    return null;
  }
}

class InvoiceForm extends ConsumerStatefulWidget {
  /// Una foto ya tomada, para leerla al abrir.
  final XFile? photo;
  const InvoiceForm({super.key, this.photo});
  @override
  ConsumerState<InvoiceForm> createState() => _InvoiceFormState();
}

class _InvoiceFormState extends ConsumerState<InvoiceForm> {
  final _xmlCtrl = TextEditingController();
  final _merchantCtrl = TextEditingController();
  final _totalCtrl = TextEditingController();
  DateTime _date = DateTime.now();
  String? _account;
  String? _category;
  double? _iva;
  bool _isReading = false;
  String? _message;

  @override
  void initState() {
    super.initState();
    if (widget.photo case final photo?) _readPhoto(photo);
  }

  @override
  void dispose() {
    _xmlCtrl.dispose();
    _merchantCtrl.dispose();
    _totalCtrl.dispose();
    super.dispose();
  }

  /// Pone en el formulario lo que se leyó. Lo que falta se queda como estaba.
  void _fill(SriInvoice invoice, String nothingFound) {
    final now = DateTime.now();
    setState(() {
      _message = invoice.total == null
          ? nothingFound
          : tr('Compara estos datos con la factura antes de guardar.');
      _iva = invoice.iva;
      if (invoice.total != null) {
        _totalCtrl.text = invoice.total!.toStringAsFixed(2);
      }
      if (invoice.date case final day?) {
        _date = DateTime(day.year, day.month, day.day, now.hour, now.minute);
      }
      if (invoice.merchant case final merchant?) {
        _merchantCtrl.text = merchant;
        _category = categoryFor(StatementRow(_date, merchant, -1),
                ref.read(transactionsListProvider), ref.read(categoriesProvider)) ??
            _category;
      }
    });
  }

  Future<void> _takePhoto(ImageSource source) async {
    try {
      // Cambiarle el tamaño dejaría otra copia en Android, y los demás datos piden acceso a todas las fotos del iPhone.
      final photo = await ImagePicker()
          .pickImage(source: source, requestFullMetadata: false);
      if (photo != null && mounted) await _readPhoto(photo);
    } on PlatformException {
      if (!mounted) return;
      setState(() => _message = source == ImageSource.camera
          ? tr('No se pudo abrir la cámara. Revisa que tenga permiso, o elige una foto.')
          : tr('No se pudieron abrir tus fotos.'));
    }
  }

  Future<void> _readPhoto(XFile photo) async {
    setState(() {
      _isReading = true;
      _message = null;
    });
    var lines = const <ReadLine>[];
    try {
      lines = await readText(photo.path);
    } on PlatformException {
      // Se dice abajo: no se encontró nada.
    } finally {
      // Es una copia. La foto original sigue en la galería.
      File(photo.path).delete().ignore();
    }
    if (!mounted) return;
    setState(() => _isReading = false);
    _fill(readReceipt(lines, DateTime.now()),
        tr('No encontramos el total en la foto. Escríbelo tú, o prueba con otra más de cerca y con buena luz.'));
  }

  Future<void> _openXml() async {
    final file = await openFile(acceptedTypeGroups: [
      XTypeGroup(
        label: tr('Factura XML'),
        extensions: const ['xml'],
        // Algunos teléfonos no reconocen el tipo de un archivo descargado.
        mimeTypes: const ['text/xml', 'application/xml', 'text/plain', 'application/octet-stream'],
        uniformTypeIdentifiers: const ['public.xml', 'public.plain-text'],
      )
    ]);
    if (file == null) return;
    final xml = utf8.decode(await file.readAsBytes(), allowMalformed: true);
    if (mounted) _readXml(xml);
  }

  void _readXml(String xml) => _fill(
      SriInvoice.parse(xml), tr('Ese no es el XML de una factura electrónica del SRI.'));

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(authSessionProvider);
    final accounts = ref.watch(moneyAccountsProvider);
    final categories =
        ref.watch(categoriesProvider).where((c) => c.type == 2).toList();
    final total = parseAmount(_totalCtrl.text) ?? 0.0;
    final small =
        TextStyle(fontSize: 12, color: context.scheme.onSurfaceVariant);

    if (!accounts.any((a) => a.name == _account)) {
      _account = accounts.firstOrNull?.name;
    }
    if (!categories.any((c) => c.name == _category)) {
      _category = categories.firstOrNull?.name;
    }
    final repeated = ref
        .watch(transactionsListProvider)
        .where((t) =>
            t.type == 2 &&
            (t.amount - total).abs() < 0.005 &&
            DateUtils.isSameDay(t.date, _date))
        .firstOrNull;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(tr('Anotar una factura'),
            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
        const SizedBox(height: 14),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            if (canReadText) ...[
              FilledButton.icon(
                onPressed:
                    _isReading ? null : () => _takePhoto(ImageSource.camera),
                icon: const Icon(Icons.photo_camera_outlined, size: 18),
                label: Text(tr('Tomar foto')),
              ),
              FilledButton.tonalIcon(
                onPressed:
                    _isReading ? null : () => _takePhoto(ImageSource.gallery),
                icon: const Icon(Icons.photo_library_outlined, size: 18),
                label: Text(tr('Elegir foto')),
              ),
            ],
            FilledButton.tonalIcon(
              onPressed: _isReading ? null : _openXml,
              icon: const Icon(Icons.file_open_outlined, size: 18),
              label: Text(tr('Abrir XML')),
            ),
          ],
        ),
        const SizedBox(height: 8),
        if (canReadText)
          Text(
              tr('La foto se lee en este dispositivo. No se guarda ni se envía a nadie.{}', [defaultTargetPlatform == TargetPlatform.android ? tr(' Google, que hizo el lector, recibe datos técnicos de su uso, nunca la foto ni lo que dice.') : '']),
              style: small)
        else
          Text(tr('Las fotos se leen en la app para teléfonos.'), style: small),
        if (_isReading || _message != null)
          Semantics(
            container: true,
            liveRegion: true,
            child: Card(
              margin: const EdgeInsets.only(top: 12),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Text(_isReading ? tr('Leyendo la foto...') : _message!),
              ),
            ),
          ),
        const SizedBox(height: 14),
        TextField(
          controller: _merchantCtrl,
          decoration: InputDecoration(
              labelText: tr('Comercio'), prefixIcon: const Icon(Icons.storefront)),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _totalCtrl,
          onChanged: (_) => setState(() {}),
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(
            labelText: tr('Total (USD)'),
            helperText: _iva == null
                ? null
                : tr('Incluye \${} de IVA.', [_iva!.toStringAsFixed(2)]),
            prefixIcon: const Icon(Icons.attach_money),
          ),
        ),
        const SizedBox(height: 12),
        DateButton(date: _date, onChanged: (d) => setState(() => _date = d)),
        if (repeated != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
                tr('Ya anotaste un gasto de ese monto ese día: {}.', [trFilled(repeated.description)]),
                style: TextStyle(color: context.scheme.error)),
          ),
        const SizedBox(height: 12),
        if (accounts.isNotEmpty)
          DropdownButtonFormField<String>(
            initialValue: _account,
            isExpanded: true,
            decoration: InputDecoration(labelText: tr('Pagada con')),
            items: [
              for (final a in accounts)
                DropdownMenuItem(
                    value: a.name,
                    child: Text('${trFilled(a.name)} (${trFilled(a.type)})',
                        overflow: TextOverflow.ellipsis)),
            ],
            onChanged: (v) => setState(() => _account = v),
          ),
        const SizedBox(height: 12),
        if (categories.isNotEmpty)
          DropdownButtonFormField<String>(
            // La lectura puede cambiarla, y este campo solo mira su valor al crearse.
            key: ValueKey(_category),
            initialValue: _category,
            isExpanded: true,
            decoration: InputDecoration(labelText: tr('Categoría')),
            items: [
              for (final c in categories)
                DropdownMenuItem(
                    value: c.name,
                    child: Text(trFilled(c.name), overflow: TextOverflow.ellipsis)),
            ],
            onChanged: (v) => setState(() => _category = v),
          ),
        const SizedBox(height: 12),
        TextField(
          controller: _xmlCtrl,
          onChanged: _readXml,
          decoration: InputDecoration(
              labelText: tr('También puedes pegar el XML aquí'),
              prefixIcon: const Icon(Icons.code)),
        ),
        const SizedBox(height: 20),
        FormButtons(
          save: SaveButton(
            label: tr('Guardar factura'),
            onPressed: () async {
              final total = parseAmount(_totalCtrl.text) ?? 0;
              if (total <= 0) {
                setState(() => _message = tr('Escribe el total de la factura.'));
                return;
              }
              final account = _account, category = _category;
              if (account == null || category == null || user == null) return;
              final merchant = _merchantCtrl.text.trim();
              final name = merchant.isEmpty ? 'Factura' : merchant;
              final saved = await runAction(
                context,
                () => ref.read(householdActionsProvider).addMovement(TxItem(
                      id: newLocalId(),
                      description: _iva == null
                          ? name
                          : '$name (IVA: \$${_iva!.toStringAsFixed(2)})',
                      amount: total,
                      type: 2,
                      categoryName: category,
                      accountName: account,
                      memberName: user.fullName,
                      date: _date,
                    )),
              );
              if (saved && context.mounted) Navigator.pop(context);
            },
          ),
        ),
      ],
    );
  }
}
