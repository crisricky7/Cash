import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:xml/xml.dart';

import 'language.dart';

// ============================================================================
// ARCHIVOS DE EXCEL: LEE .XLSX, .XLS Y PÁGINAS QUE ALGUNOS BANCOS LLAMAN .XLS, Y ESCRIBE .XLSX
// ============================================================================
typedef Sheet = List<List<String>>; // Filas de celdas

class _HasPassword implements Exception {
  const _HasPassword();
}

/// Las hojas de un archivo de Excel. Una fecha queda como la guarda Excel, en días desde 1900: quien lee sabe qué
/// columna tiene fechas. Unos libros hechos en Mac los cuentan desde 1904.
typedef Workbook = (List<Sheet>, {bool from1904});

/// Null si [bytes] no es un archivo de Excel. Lanza [FormatException] con un texto para la persona.
Workbook? readSpreadsheet(Uint8List bytes) {
  bool startsWith(List<int> start) =>
      bytes.length > start.length &&
      start.indexed.every((b) => bytes[b.$1] == b.$2);
  final read = startsWith(const [0x50, 0x4b])
      ? _readXlsx
      : startsWith(const [0xd0, 0xcf, 0x11, 0xe0])
          ? _readXls
          : null;
  if (read == null) return null;
  try {
    final book = read(bytes);
    if (book.$1.isEmpty) throw const FormatException('Sin hojas');
    return book;
  } on _HasPassword {
    throw FormatException(
        tr('Ese archivo de Excel tiene contraseña. Ábrelo, copia las filas con sus títulos y pégalas aquí.'));
  } catch (_) {
    throw FormatException(
        tr('No se pudo leer ese archivo de Excel. Ábrelo, copia las filas con sus títulos y pégalas aquí.'));
  }
}

/// Las filas de todas las tablas de una página, o null si [text] no tiene ninguna.
Sheet? readHtmlTables(String text) {
  final rows = text.split(RegExp(r'<tr\b', caseSensitive: false)).skip(1);
  if (rows.isEmpty) return null;
  final cell = RegExp(r'<t[dh]\b([^>]*)>(.*?)(?=</?t[dhr]\b|$)',
      caseSensitive: false, dotAll: true);
  final width = RegExp(r'colspan\W+(\d+)', caseSensitive: false);
  return [
    for (final row in rows)
      [
        for (final c in cell.allMatches(row)) ...[
          const XmlDefaultEntityMapping.html5()
              .decode(c[2]!.replaceAll(RegExp(r'<[^>]*>'), ' '))
              .trim(),
          // Una celda ancha ocupa también las columnas siguientes.
          for (var i = int.parse(width.firstMatch(c[1]!)?[1] ?? '1'); i > 1; i--)
            '',
        ]
      ]
  ];
}

/// Con decimales fijos, ninguno se confunde con un separador de miles, y una hora no cambia de día al redondear.
String _numberText(double value) =>
    value.toStringAsFixed(value == value.roundToDouble() ? 0 : 6);

/// El tipo de lo que escribe [writeSpreadsheet].
const spreadsheetType = 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet';

/// Un .xlsx con una hoja por cada nombre de [sheets]. En todas, la primera fila son los títulos.
///
/// Un [DateTime] queda como fecha y un número como monto, para sumar y filtrar en cualquier idioma. Un CSV no sirve
/// para eso: con el idioma del Ecuador, Excel usa la coma para los decimales y lo abre todo en una columna.
Uint8List writeSpreadsheet(Map<String, List<List<Object>>> sheets) {
  // Hay signos que XML no admite, como los que quedan al copiar de algunos programas.
  String escape(String text) => XmlText(
          text.replaceAll(RegExp(r'[\x00-\x08\x0b\x0c\x0e-\x1f\ufffe\uffff]'), ''))
      .toXmlString();
  String cell(Object value, {required bool isTitle}) => switch (value) {
        final DateTime day =>
          '<c s="1"><v>${DateTime.utc(day.year, day.month, day.day).difference(DateTime.utc(1899, 12, 30)).inDays}</v></c>',
        final num amount => '<c s="2"><v>${amount.toStringAsFixed(2)}</v></c>',
        _ =>
          '<c s="${isTitle ? 3 : 0}" t="inlineStr"><is><t xml:space="preserve">${escape('$value')}</t></is></c>',
      };
  const main = 'http://schemas.openxmlformats.org/spreadsheetml/2006/main';
  const links = 'http://schemas.openxmlformats.org/officeDocument/2006/relationships';
  const package = 'http://schemas.openxmlformats.org/package/2006';
  const type = 'application/vnd.openxmlformats-officedocument.spreadsheetml';
  const font = '<sz val="11"/><name val="Calibri"/>';
  final numbered = [
    for (final (i, MapEntry(:key, :value)) in sheets.entries.indexed)
      (i + 1, key, value)
  ];
  final parts = {
    '[Content_Types].xml': '<Types xmlns="$package/content-types">'
        '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
        '<Default Extension="xml" ContentType="application/xml"/>'
        '<Override PartName="/xl/workbook.xml" ContentType="$type.sheet.main+xml"/>'
        '<Override PartName="/xl/styles.xml" ContentType="$type.styles+xml"/>'
        '${[
      for (final (n, _, _) in numbered)
        '<Override PartName="/xl/worksheets/sheet$n.xml" ContentType="$type.worksheet+xml"/>'
    ].join()}</Types>',
    '_rels/.rels': '<Relationships xmlns="$package/relationships">'
        '<Relationship Id="rId1" Type="$links/officeDocument" Target="xl/workbook.xml"/></Relationships>',
    'xl/workbook.xml': '<workbook xmlns="$main" xmlns:r="$links"><bookViews><workbookView/></bookViews>'
        '<sheets>${[
      for (final (n, name, _) in numbered)
        '<sheet name="${escape(name)}" sheetId="$n" r:id="rId$n"/>'
    ].join()}</sheets></workbook>',
    'xl/_rels/workbook.xml.rels': '<Relationships xmlns="$package/relationships">'
        '${[
      for (final (n, _, _) in numbered)
        '<Relationship Id="rId$n" Type="$links/worksheet" Target="worksheets/sheet$n.xml"/>'
    ].join()}'
        '<Relationship Id="rId0" Type="$links/styles" Target="styles.xml"/></Relationships>',
    // Los formatos 14 y 4 son la fecha y el monto como se escriben en el idioma de cada Excel.
    'xl/styles.xml': '<styleSheet xmlns="$main">'
        '<fonts count="2"><font>$font</font><font><b/>$font</font></fonts>'
        '<fills count="2"><fill><patternFill patternType="none"/></fill><fill><patternFill patternType="gray125"/></fill></fills>'
        '<borders count="1"><border/></borders><cellStyleXfs count="1"><xf numFmtId="0" fontId="0"/></cellStyleXfs>'
        '<cellXfs count="4"><xf numFmtId="0" fontId="0"/><xf numFmtId="14" fontId="0" applyNumberFormat="1"/>'
        '<xf numFmtId="4" fontId="0" applyNumberFormat="1"/><xf numFmtId="0" fontId="1" applyFont="1"/></cellXfs></styleSheet>',
    for (final (n, _, rows) in numbered)
      'xl/worksheets/sheet$n.xml': '<worksheet xmlns="$main"><sheetViews><sheetView workbookViewId="0">'
          '<pane ySplit="1" topLeftCell="A2" activePane="bottomLeft" state="frozen"/></sheetView></sheetViews>'
          '<cols><col min="1" max="${rows.first.length}" width="22" customWidth="1"/></cols><sheetData>'
          '${[
        for (final (i, row) in rows.indexed)
          '<row>${row.map((v) => cell(v, isTitle: i == 0)).join()}</row>'
      ].join()}'
          '</sheetData></worksheet>',
  };
  final zip = Archive();
  for (final MapEntry(:key, :value) in parts.entries) {
    zip.addFile(ArchiveFile.bytes(key,
        utf8.encode('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n$value')));
  }
  return ZipEncoder().encodeBytes(zip);
}

void _put(List<String> row, int column, String text) {
  while (row.length <= column) {
    row.add('');
  }
  row[column] = text;
}

/// Un .xlsx es un .zip con un archivo XML por hoja, y otro con los textos.
Workbook _readXlsx(Uint8List bytes) {
  final files = {
    for (final file in ZipDecoder().decodeBytes(bytes))
      if (file.isFile) file.name.toLowerCase(): file
  };
  // Unos programas ponen un prefijo a los nombres: <x:row> en vez de <row>.
  Iterable<XmlElement> find(XmlNode from, String name) =>
      from.descendantElements.where((e) => e.localName == name);
  XmlDocument open(String name) =>
      XmlDocument.parse(utf8.decode(files[name]!.readBytes()!));
  // Un texto con varios formatos viene en partes. "rPh" es cómo se pronuncia, en japonés.
  String textOf(XmlElement element) => find(element, 't')
      .where((t) => t.parentElement?.localName != 'rPh')
      .map((t) => t.innerText)
      .join();

  final texts = [
    for (final name in files.keys)
      if (name.endsWith('/sharedstrings.xml'))
        for (final text in find(open(name), 'si')) textOf(text)
  ];
  final sheets = [
    for (final name in files.keys)
      if (RegExp(r'worksheets/[^/]+\.xml$').hasMatch(name)) name
  ]..sort((a, b) => a.length == b.length ? a.compareTo(b) : a.length - b.length);
  final from1904 = files.containsKey('xl/workbook.xml') &&
      find(open('xl/workbook.xml'), 'workbookPr')
          .any((e) => ['1', 'true'].contains(e.getAttribute('date1904')));
  return ([
    for (final name in sheets)
      [
        for (final row in find(open(name), 'row'))
          () {
            final cells = <String>[];
            for (final cell in find(row, 'c')) {
              final value = find(cell, 'v').firstOrNull?.innerText ?? '';
              // "B7" es la columna 1. Las celdas vacías no siempre están.
              var column = 0;
              for (final letter in (cell.getAttribute('r') ?? '').codeUnits) {
                if (letter > 0x40) column = column * 26 + letter - 0x40;
              }
              _put(
                  cells,
                  column == 0 ? cells.length : column - 1,
                  switch (cell.getAttribute('t')) {
                    'inlineStr' => textOf(cell),
                    _ when value.isEmpty => '',
                    's' => texts[int.parse(value)],
                    null || 'n' => _numberText(double.parse(value)),
                    _ => value,
                  });
            }
            return cells;
          }()
      ]
  ], from1904: from1904);
}

/// Un .xls es una lista de registros, cada uno con su tipo y su tamaño: [MS-XLS] en learn.microsoft.com.
Workbook _readXls(Uint8List bytes) {
  final book = _workbookOf(bytes);
  final data = ByteData.sublistView(book);
  int u16(int at) => data.getUint16(at, Endian.little);
  final sheets = <Sheet>[];
  final open = <Sheet?>[]; // Un gráfico va dentro de su hoja, y no tiene celdas
  final texts = <String>[];
  var formula = 0; // Dónde está la fórmula que espera su texto
  var from1904 = false;

  void put(int cell, String text, [int? column]) {
    final sheet = open.lastOrNull;
    if (sheet == null) return;
    while (sheet.length <= u16(cell)) {
      sheet.add([]);
    }
    _put(sheet[u16(cell)], column ?? u16(cell + 2), text);
  }

  // Un entero de 30 bits, o la mitad alta de un decimal. El primer bit dice que va multiplicado por cien.
  String shortNumber(int at) {
    final raw = data.getInt32(at, Endian.little), flags = raw & 3;
    final value = flags > 1
        ? (raw - flags) / 4
        : (ByteData(8)..setInt32(4, raw - flags, Endian.little))
            .getFloat64(0, Endian.little);
    return _numberText(flags.isOdd ? value / 100 : value);
  }

  for (var at = 0; at + 4 <= book.length;) {
    final type = u16(at), cell = at + 4;
    var end = cell + u16(at + 2);
    // Un texto largo sigue en los registros siguientes.
    final parts = [(cell, end)];
    while (end + 4 <= book.length && u16(end) == 0x3c) {
      parts.add((end + 4, end + 4 + u16(end + 2)));
      end = parts.last.$2;
    }
    at = end;
    switch (type) {
      case 0x809: // Empieza una hoja, un gráfico o la parte común
        open.add(u16(cell + 2) == 0x10 ? [] : null);
        if (open.last case final sheet?) sheets.add(sheet);
      case 0xa:
        open.removeLast();
      case 0x22:
        from1904 = u16(cell) == 1;
      case 0x2f:
        throw const _HasPassword();
      case 0xfc: // Los textos de todo el libro
        final reader = _TextReader(data, parts)..skip(4);
        for (var left = reader.number(4); left > 0 && !reader.isDone; left--) {
          texts.add(reader.text());
        }
      case 0xfd:
        put(cell, texts[data.getUint32(cell + 6, Endian.little)]);
      case 0x204:
        put(cell, (_TextReader(data, parts)..skip(6)).text());
      case 0x203:
        put(cell, _numberText(data.getFloat64(cell + 6, Endian.little)));
      case 0x27e:
        put(cell, shortNumber(cell + 6));
      case 0xbd: // Varios números seguidos
        for (var i = 0; cell + 4 + i * 6 + 6 < end; i++) {
          put(cell, shortNumber(cell + 6 + i * 6), u16(cell + 2) + i);
        }
      case 0x6: // Una fórmula, con su último resultado
        if (u16(cell + 12) != 0xffff) {
          put(cell, _numberText(data.getFloat64(cell + 6, Endian.little)));
        }
        formula = cell;
      case 0x207:
        put(formula, _TextReader(data, parts).text());
    }
  }
  return (sheets, from1904: from1904);
}

/// Lee textos de [_parts], uno tras otro.
class _TextReader {
  final ByteData _data;
  final List<(int, int)> _parts;
  int _part = 0;
  int _at;
  _TextReader(this._data, this._parts) : _at = _parts.first.$1;

  bool get isDone => _at >= _parts[_part].$2 && _part + 1 == _parts.length;

  void _next() {
    while (_at >= _parts[_part].$2) {
      _at = _parts[++_part].$1;
    }
  }

  int number(int size) {
    _next();
    final value = switch (size) {
      1 => _data.getUint8(_at),
      2 => _data.getUint16(_at, Endian.little),
      _ => _data.getUint32(_at, Endian.little),
    };
    _at += size;
    return value;
  }

  void skip(int size) {
    while (size > 0) {
      _next();
      final step = min(size, _parts[_part].$2 - _at);
      _at += step;
      size -= step;
    }
  }

  String text() {
    final length = number(2);
    var flags = number(1);
    final formats = flags & 8 == 0 ? 0 : number(2);
    final extra = flags & 4 == 0 ? 0 : number(4);
    final letters = <int>[];
    while (letters.length < length) {
      // Cada parte dice de nuevo si sus letras son de uno o de dos bytes.
      if (_at >= _parts[_part].$2) flags = number(1);
      letters.add(number(1 + flags % 2));
    }
    skip(formats * 4 + extra);
    return String.fromCharCodes(letters);
  }
}

/// Un .xls es como un disco: su índice dice qué sectores forman cada archivo que hay dentro. [MS-CFB].
Uint8List _workbookOf(Uint8List bytes) {
  final disk = ByteData.sublistView(bytes);
  int u32(ByteData from, int at) => from.getUint32(at, Endian.little);
  final sector = 1 << disk.getUint16(0x1e, Endian.little);

  Uint8List chain(int first, List<int> next, Uint8List from, int size, int start) {
    final out = BytesBuilder(copy: false);
    // Los números más altos son marcas, como el final de la cadena.
    for (var i = first; i < 0xfffffffa; i = next[i]) {
      final at = start + i * size;
      out.add(Uint8List.sublistView(from, at, min(at + size, from.length)));
      if (out.length > from.length) throw const FormatException('Cadena sin fin');
    }
    return out.takeBytes();
  }

  final next = <int>[];
  for (var i = 0; i < min(u32(disk, 0x2c), 109); i++) {
    final at = (u32(disk, 0x4c + i * 4) + 1) * sector;
    for (var j = 0; j < sector; j += 4) {
      next.add(u32(disk, at + j));
    }
  }
  Uint8List file(int first) => chain(first, next, bytes, sector, sector);

  final index = ByteData.sublistView(file(u32(disk, 0x30)));
  for (var at = 0; at + 128 <= index.lengthInBytes; at += 128) {
    final name = String.fromCharCodes([
      for (var i = 0; i < index.getUint16(at + 0x40, Endian.little) - 2; i += 2)
        index.getUint16(at + i, Endian.little)
    ]);
    if (name == 'EncryptedPackage') throw const _HasPassword();
    if (name.toLowerCase() != 'workbook') continue;
    final first = u32(index, at + 0x74), size = u32(index, at + 0x78);
    if (size >= u32(disk, 0x38)) return Uint8List.sublistView(file(first), 0, size);
    // Uno pequeño va en sectores más cortos, dentro del primer archivo del índice.
    final short = ByteData.sublistView(file(u32(disk, 0x3c)));
    return Uint8List.sublistView(
        chain(
            first,
            [for (var i = 0; i < short.lengthInBytes; i += 4) u32(short, i)],
            file(u32(index, 0x74)),
            1 << disk.getUint16(0x20, Endian.little),
            0),
        0,
        size);
  }
  throw const FormatException('Sin libro');
}
