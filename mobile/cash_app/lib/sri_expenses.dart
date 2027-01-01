import 'dart:convert';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app_name.dart';
import 'bank_statement.dart';
import 'household_actions.dart';
import 'language.dart';
import 'models.dart';
import 'money.dart';
import 'movements.dart';
import 'providers.dart';
import 'storage.dart';

// ============================================================================
// GASTOS PERSONALES PARA EL SRI: LOS QUE REBAJAN EL IMPUESTO A LA RENTA
// ============================================================================
/// A dónde va un gasto. Primero los tipos, en el orden del formulario del SRI.
enum SriType {
  housing,
  education,
  health,
  clothing,
  food,
  tourism,
  none, // No cuenta
  unclear; // Falta que la persona elija

  static final counted = values.sublist(0, none.index);

  String get label => switch (this) {
        housing => tr('Vivienda'),
        education => tr('Educación, arte y cultura'),
        health => tr('Salud'),
        clothing => tr('Vestimenta'),
        food => tr('Alimentación'),
        tourism => tr('Turismo'),
        none => tr('No cuenta'),
        unclear => tr('Falta elegir el tipo'),
      };

  /// Según el SRI:
  /// https://files.eluniverso.com/archivos/2019/01/gastos_personales_conceptos_y_ejemplos.pdf
  /// https://www.elcomercio.com/actualidad/negocios/deducir-gasto-personal-computadoras-sri/
  /// https://www.expreso.ec/actualidad/economia/gastos-deducibles-en-su-declaracion-del-arriendo-la-comida-para-mascotas-274227.html
  String get help => switch (this) {
        housing =>
          tr('De la casa donde vives: arriendo, luz, agua, gas, teléfono fijo, condominio, predial, arreglos e intereses de la hipoteca.'),
        education =>
          tr('Pensión y matrícula, útiles, uniformes, transporte escolar, cursos, libros, cine, e internet si es para estudiar.'),
        health => tr('Médicos, medicinas, exámenes, lentes, seguro médico y veterinario.'),
        clothing => tr('Ropa y zapatos.'),
        food => tr('Comida, restaurantes, comida de mascotas y pensiones alimenticias.'),
        tourism => tr('Hoteles, pasajes y paseos dentro del Ecuador.'),
        none => tr('Gasolina, taxis, celular y lo que no entra en los demás tipos.'),
        unclear => tr('Toca cada gasto y elige en qué tipo va. {} lo recuerda para los que se llaman igual.', [appName]),
      };
}

/// Lo que dice cada palabra, en un gasto o en una categoría. En un gasto vale la primera fila que tiene una.
const _knownWords = [
  // Antes que "uber", por Uber Eats, y que "bus", por el bus escolar.
  (SriType.food, KnownWords.delivery),
  (SriType.education, [...KnownWords.school, 'escolar', 'guarderia', 'educacion']),
  (SriType.none, [...KnownWords.transport, 'transporte', 'comision', 'costo']),
  (SriType.food, [
    ...KnownWords.meals, 'desayuno', 'merienda', 'comida', 'alimento', 'alimentacion', 'mercado', 'supermercado', //
    'comisariato', 'supermaxi', 'megamaxi', 'panaderia', 'food', 'groceries'
  ]),
  (SriType.health, [
    ...KnownWords.health, 'salud', 'consulta', 'dr', 'dra', 'dental', 'odontologo', 'odontologa', 'laboratorio', //
    'optica', 'lentes', 'vacuna', 'terapia', 'psicologo', 'psicologa', 'pediatra', 'veterinario', 'veterinaria',
    'health', 'vet'
  ]),
  (SriType.clothing, [
    'ropa', 'zapato', 'calzado', 'vestimenta', 'camisa', 'camiseta', 'pantalon', 'pantalones', 'vestido', //
    'etafashion', 'deprati', 'prati', 'clothes', 'clothing', 'shoe'
  ]),
  (SriType.housing, [
    ...KnownWords.utilities, 'arriendo', 'alquiler', 'vivienda', 'condominio', 'alicuota', 'predial', //
    'plomero', 'electricista', 'ferreteria', 'rent'
  ]),
  (SriType.tourism, ['hotel', 'hostal', 'hosteria', 'hostel', 'turismo']),
  (SriType.education, [
    ...KnownWords.cinema, 'curso', 'libro', 'libreria', 'papeleria', 'uniforme', 'museo', 'teatro', 'course', 'book' //
  ]),
  // Depende de para qué fue, de dónde o de qué parte: un viaje al exterior o el capital de una hipoteca no cuentan. De
  // un pago o un retiro del banco no se sabe qué se compró.
  (SriType.unclear, [
    ...KnownWords.internet, 'vuelo', 'avianca', 'latam', 'airbnb', 'booking', 'flight', 'hipoteca', 'mortgage', //
    'matricula', 'seguro', 'ocio', 'salida', 'pago', 'tarjeta', 'transferencia', 'transf', 'retiro', 'cajero', //
    'atm', 'insurance', 'payment', 'transfer'
  ]),
  (SriType.none, [...KnownWords.phone, 'celular', ...KnownWords.streaming, 'interes', 'intereses']),
];

/// Los valores de cada año. En febrero hay que agregar la canasta familiar básica de enero, que publica el INEC, y en
/// diciembre el ingreso hasta el que no se paga impuesto. Mientras falta uno, se usa el último.
/// https://www.primicias.ec/economia/tabla-decuento-gastos-personales-impuesto-renta-canastas-basicas-sri-115251/
/// https://eluniverso.com/economia/finanzas/tabla-impuesto-a-la-renta-2027-sri-nota/
const _baskets = {2025: 798.31, 2026: 821.80};
const _taxFree = {2025: 12081.0, 2026: 12208.0, 2027: 12452.0};

final firstSriYear = _baskets.keys.first;

/// El año de la última canasta que se conoce.
final lastSriYear = _baskets.keys.last;

/// Quien gana hasta esto en [year] no paga impuesto a la renta.
double sriTaxFreeIncome(int year) => _taxFree[year] ?? _taxFree.values.last;

/// El año que interesa: hasta marzo, el que terminó, porque su anexo se presenta en febrero.
int sriYearOf(DateTime today) => today.month <= 3 ? today.year - 1 : today.year;

/// El IVA más alto de estos años. Las medicinas, un arriendo y muchos alimentos no lo llevan.
const _highestVat = 0.15;

/// Lo que se sabe del IVA de un gasto: solo el de una factura, que lo deja en la descripción.
double? vatOf(TxItem t) =>
    parseAmount(RegExp(r'\(IVA: \$([\d.,]+)\)').firstMatch(t.description)?[1] ?? '');

/// Lo que la persona dijo. Se guarda en su dispositivo.
class SriSettings {
  /// Cinco vale por cinco o más.
  final int dependents;

  /// Discapacidad, o una enfermedad catastrófica, rara o huérfana, suya o de una carga.
  final bool hasDisability;

  /// El tipo que eligió para los gastos con un texto, y para los de una categoría que no dicen nada.
  final Map<String, SriType> _texts, _categories;

  const SriSettings(
      {this.dependents = 0,
      this.hasDisability = false,
      Map<String, SriType> texts = const {},
      Map<String, SriType> categories = const {}})
      : _texts = texts,
        _categories = categories;

  static String _key(String email) =>
      'cash_u_${email.toLowerCase().trim()}_sri';

  /// Lo que guardó una cuenta en este dispositivo, como lo lee [SriSettings.of].
  static List<dynamic> saved(String email) =>
      jsonDecode(globalPrefs.getString(_key(email)) ?? '[]');

  static Future<void> forget(String email) => globalPrefs.remove(_key(email));

  /// Suma [saved] a [start]. Lo que no entiende, quizás de otra versión, no lo toma en cuenta.
  factory SriSettings.of(List<dynamic> saved,
      [SriSettings start = const SriSettings()]) {
    final types = SriType.values.asNameMap();
    return saved.fold(
        start,
        (settings, one) => switch (one) {
              {'dependents': final int count, 'disability': final bool has} =>
                settings.copyWith(
                    dependents: count.clamp(0, 5), hasDisability: has),
              {'text': final String text, 'type': final type}
                  when types.containsKey(type) =>
                settings.copyWith(texts: {text: types[type]!}),
              {'category': final String name, 'type': final type}
                  when types.containsKey(type) =>
                settings.copyWith(categories: {name: types[type]!}),
              _ => settings,
            });
  }

  /// Como lista, que es como van las partes de una copia de seguridad.
  List<dynamic> toJson() => [
        {'dependents': dependents, 'disability': hasDisability},
        for (final MapEntry(:key, :value) in _texts.entries)
          {'text': key, 'type': value.name},
        for (final MapEntry(:key, :value) in _categories.entries)
          {'category': key, 'type': value.name},
      ];

  /// [texts] y [categories] se suman a los que ya había.
  SriSettings copyWith(
          {int? dependents,
          bool? hasDisability,
          Map<String, SriType> texts = const {},
          Map<String, SriType> categories = const {}}) =>
      SriSettings(
          dependents: dependents ?? this.dependents,
          hasDisability: hasDisability ?? this.hasDisability,
          texts: {..._texts, ...texts},
          categories: {..._categories, ...categories});

  /// Hasta cuánto cuentan los gastos de [year], en canastas básicas según las cargas. Ley de Régimen Tributario Interno:
  /// https://www.eeasa.com.ec/content/uploads/2025/12/LEY-DE-REGIMEN-TRIBUTARIO-INTERNO.pdf
  double limit(int year) =>
      (_baskets[year] ?? _baskets.values.last) *
      (hasDisability ? 100 : const [7, 9, 11, 14, 17, 20][dependents]);

  SriType typeOf(TxItem t) {
    final said = _typeByText(t);
    if (said != null && said != SriType.unclear) return said;
    final category = _typesIn(t.categoryName).toSet();
    return _categories[t.categoryName] ??
        said ??
        // "Educación y Salud" nombra dos tipos, y no dice cuál es.
        (category.length == 1 ? category.single : SriType.unclear);
  }

  /// Si el texto de un gasto no alcanza para saber su tipo, y lo que se elija para su categoría vale para él.
  bool followsCategory(TxItem t) =>
      const [null, SriType.unclear].contains(_typeByText(t));

  SriType? _typeByText(TxItem t) =>
      _texts[_textOf(t)] ??
      // Sin descripción, un gasto lleva el nombre de su categoría.
      (t.description == t.categoryName
          ? null
          : _typesIn(t.description).firstOrNull);

  static Iterable<SriType> _typesIn(String text) {
    final words = SmartInputParser.wordsOf(text);
    return _knownWords
        .where((row) => SmartInputParser.mentions(words, row.$2))
        .map((row) => row.$1);
  }
}

/// Lo que tienen en común los gastos que se llaman igual.
String _textOf(TxItem t) {
  final key = textKey(t.description);
  return key.isEmpty ? t.description.trim() : key;
}

final sriSettingsProvider =
    NotifierProvider<SriSettingsNotifier, SriSettings>(SriSettingsNotifier.new);

class SriSettingsNotifier extends Notifier<SriSettings> {
  @override
  SriSettings build() {
    final email = ref.watch(authSessionProvider)?.email;
    return email == null
        ? const SriSettings()
        : SriSettings.of(SriSettings.saved(email));
  }

  void change(SriSettings settings) {
    final email = ref.read(authSessionProvider)?.email;
    if (email == null) return;
    globalPrefs.setString(
        SriSettings._key(email), jsonEncode(settings.toJson()));
    state = settings;
  }

  /// Suma lo que trae una copia, o lo que guardó otra cuenta en este dispositivo.
  void add(List<dynamic> saved) => change(SriSettings.of(saved, state));
}

/// Todos los gastos de un año.
final sriExpensesProvider = FutureProvider.autoDispose
    .family<List<TxItem>, int>((ref, year) => ref
        .watch(householdActionsProvider)
        .everyMovement(MovementFilter(
            type: 2, from: DateTime(year), to: DateTime(year, 12, 31))));

/// Cuántos meses de [year] que ya terminaron no tienen ningún gasto.
int emptyMonths(List<TxItem> expenses, int year, DateTime today) {
  final ended = year < today.year ? 12 : today.month - 1;
  return ended -
      {
        for (final t in expenses)
          if (t.date.month <= ended) t.date.month
      }.length;
}

/// Gastos que se llaman igual y van en el mismo tipo.
class SriGroup {
  final SriType type;

  /// Lo mismo que [SriSettings.followsCategory].
  final bool followsCategory;

  /// Primero el más reciente.
  final List<TxItem> items;
  SriGroup(this.type, this.followsCategory, List<TxItem> items)
      : items = [...items]..sort((a, b) => b.date.compareTo(a.date));

  /// La clave con la que se recuerda su tipo.
  String get key => _textOf(items.first);
  String get name => trFilled(
      items.first.description.replaceFirst(RegExp(r' \(IVA: [^)]*\)$'), ''));
  String get category => items.first.categoryName;
  double get total => items.fold(0.0, (sum, t) => sum + t.amount);
}

/// Los gastos de un año, repartidos en los tipos del SRI.
class SriSummary {
  final int year;
  final double limit;

  /// Primero los de mayor total.
  final List<SriGroup> groups;
  SriSummary._(this.year, this.limit, this.groups);

  factory SriSummary(int year, List<TxItem> expenses, SriSettings settings) {
    final found = <(SriType, String), List<TxItem>>{};
    for (final t in expenses) {
      found.putIfAbsent((settings.typeOf(t), _textOf(t)), () => []).add(t);
    }
    return SriSummary._(year, settings.limit(year), [
      for (final MapEntry(:key, :value) in found.entries)
        SriGroup(key.$1, settings.followsCategory(value.first), value)
    ]..sort((a, b) => b.total.compareTo(a.total)));
  }

  List<SriGroup> of(SriType type) =>
      [for (final g in groups) if (g.type == type) g];

  /// Los demás a los que les vale lo que se elija para la categoría de [group].
  List<SriGroup> sameCategory(SriGroup group) => [
        if (group.followsCategory)
          for (final g in groups)
            if (g != group && g.followsCategory && g.category == group.category) g
      ];

  double _sum(SriType? type, double Function(TxItem t) value) => groups
      .where((g) => type == null ? SriType.counted.contains(g.type) : g.type == type)
      .expand((g) => g.items)
      .fold(0.0, (sum, t) => sum + value(t));

  /// Lo que se pagó, con IVA. Sin [type], en todo lo que cuenta.
  double paid([SriType? type]) => _sum(type, (t) => t.amount);

  /// El SRI pide los valores sin IVA. Cuando no se sabe cuánto fue, está entre el más alto y nada.
  ({double least, double most}) withoutVat([SriType? type]) => (
        least: _sum(type, (t) => t.amount - (vatOf(t) ?? t.amount * _highestVat / (1 + _highestVat))),
        most: _sum(type, (t) => t.amount - (vatOf(t) ?? 0)),
      );

  /// La rebaja es el 18 % de lo que cuenta, hasta el tope.
  ({double least, double most}) get rebate {
    final (:least, :most) = withoutVat();
    return (least: min(least, limit) * 0.18, most: min(most, limit) * 0.18);
  }

  /// Las hojas de un archivo de Excel: los totales, y cada gasto para compararlo con sus facturas.
  Map<String, List<List<Object>>> get sheets => {
        tr('Resumen'): [
          [
            tr('Tipo de gasto'), tr('Pagado (USD)'), //
            tr('Sin IVA, al menos (USD)'), tr('Sin IVA, hasta (USD)')
          ],
          for (final type in [...SriType.counted, null])
            [
              type?.label ?? tr('Total'),
              paid(type), withoutVat(type).least, withoutVat(type).most //
            ],
          [tr('Tope de {}', [min(year, lastSriYear)]), '', limit, limit],
          [tr('Rebaja estimada'), '', rebate.least, rebate.most],
        ],
        tr('Detalle'): [
          [
            tr('Tipo de gasto'), tr('Fecha'), tr('Descripción'), tr('Categoría'), //
            tr('Cuenta'), tr('Persona'), tr('Pagado (USD)'), tr('IVA (USD)')
          ],
          for (final type in [...SriType.counted, SriType.unclear, SriType.none])
            for (final t in of(type).expand((g) => g.items).toList()
              ..sort((a, b) => a.date.compareTo(b.date)))
              [
                type.label, t.date, trFilled(t.description), //
                trFilled(t.categoryName), trFilled(t.accountName), t.memberName,
                t.amount, vatOf(t) ?? ''
              ],
        ],
      };
}
