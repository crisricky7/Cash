import 'dart:io';
import 'dart:ui' as ui;

import 'package:cash_app/receipt.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:text_reader/text_reader.dart';

const _receipt = [
  ('SUPERMERCADO EJEMPLO S.A.', ''),
  ('R.U.C. 1790012345001', ''),
  ('MATRIZ: AV. DEMO N12-34', ''),
  ('FACTURA 001-002-000123456', ''),
  ('FECHA: 28/12/2026', 'HORA: 18:32'),
  ('2 LECHE ENTERA 1L', '2.30'),
  ('1 DETERGENTE 2KG', '10.90'),
  ('SUBTOTAL 15%', '7.85'),
  ('SUBTOTAL 0%', '5.35'),
  ('IVA 15%', '1.18'),
  ('VALOR TOTAL', '14.38'),
  ('EFECTIVO', '20.00'),
  ('CAMBIO', '5.62'),
];

/// A photo of the receipt, a little crooked.
Future<File> _photo() async {
  const size = Size(1080, 1440);
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder)
    ..drawColor(const Color(0xFF8D8478), BlendMode.src)
    ..translate(60, 90)
    ..rotate(-0.05)
    ..drawRect(const Rect.fromLTWH(0, 0, 940, 1280), Paint()..color = const Color(0xFFF4F2EE));
  for (final (row, (left, right)) in _receipt.indexed) {
    for (final (text, align) in [(left, TextAlign.left), (right, TextAlign.right)]) {
      TextPainter(
          text: TextSpan(text: text, style: const TextStyle(fontSize: 42, color: Color(0xFF3A3A3A))),
          textAlign: align,
          textDirection: TextDirection.ltr)
        ..layout(minWidth: 840)
        ..paint(canvas, Offset(50, 60 + row * 88));
    }
  }
  final image = await recorder.endRecording().toImage(size.width.toInt(), size.height.toInt());
  final png = await image.toByteData(format: ui.ImageByteFormat.png);
  return File('${Directory.systemTemp.path}/receipt.png').writeAsBytes(png!.buffer.asUint8List());
}

/// The reader of the phone itself: ML Kit on Android and Vision on an iPhone. It needs no server.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('the phone reads a photo of a receipt', (tester) async {
    expect(canReadText, isTrue);
    final lines = await readText((await _photo()).path);
    final invoice = readReceipt(lines, DateTime(2026, 12, 31));
    expect((invoice.merchant, invoice.total, invoice.iva, invoice.date),
        ('SUPERMERCADO EJEMPLO S.A.', 14.38, 1.18, DateTime(2026, 12, 28)),
        reason: lines.map((l) => l.text).join('\n'));
  });
}
