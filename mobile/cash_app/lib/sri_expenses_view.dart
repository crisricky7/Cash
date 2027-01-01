import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import 'api_client.dart';
import 'app_name.dart';
import 'bank_import.dart';
import 'common_widgets.dart';
import 'files.dart';
import 'household_actions.dart';
import 'language.dart';
import 'models.dart';
import 'money.dart';
import 'movements.dart';
import 'planning.dart';
import 'providers.dart';
import 'spreadsheet.dart';
import 'sri_expenses.dart';
import 'theme.dart';
import 'updates.dart';

/// El enlace que da https://www.gob.ec/sri/tramites/anexo-gastos-personales
const _sriOnline = 'https://srienlinea.sri.gob.ec/sri-en-linea/inicio/NAT';

final _day = DateFormat('dd/MM/yyyy');

/// La entrada a [SriExpensesView], en Copiloto.
class SriExpensesCard extends StatelessWidget {
  const SriExpensesCard({super.key});

  @override
  Widget build(BuildContext context) => Card(
        clipBehavior: Clip.antiAlias,
        child: ListTile(
          leading: CircleAvatar(
            backgroundColor: context.scheme.primaryContainer,
            child: Icon(Icons.request_quote_outlined,
                color: context.scheme.onPrimaryContainer),
          ),
          title: Text(tr('Gastos personales para el SRI'),
              style: const TextStyle(fontWeight: FontWeight.bold)),
          subtitle: Text(
              tr('Cuánto gastaste en lo que rebaja tu impuesto a la renta, y cuál es el tope.')),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
              builder: (_) => const SriExpensesView())),
        ),
      );
}

/// Los gastos de un año en los tipos del SRI, comparados con el tope.
class SriExpensesView extends ConsumerStatefulWidget {
  const SriExpensesView({super.key});
  @override
  ConsumerState<SriExpensesView> createState() => _SriExpensesViewState();
}

class _SriExpensesViewState extends ConsumerState<SriExpensesView> {
  late int _year = sriYearOf(ref.read(todayProvider));
  String? _person; // Null es todo el hogar

  void _show(int year) => setState(() {
        _year = year;
        _person = null;
      });

  Future<void> _import() async {
    await showAdaptiveSheetOrDialog(
        context: context, child: const BankImportForm());
    if (mounted) ref.invalidate(sriExpensesProvider);
  }

  @override
  Widget build(BuildContext context) {
    final today = ref.watch(todayProvider);
    // Anotó o corrigió algo otra persona.
    ref.listen(transactionsListProvider, (before, after) {
      if (movementsSignature(before ?? const []) != movementsSignature(after)) {
        ref.invalidate(sriExpensesProvider);
      }
    });
    return Scaffold(
      appBar: AppBar(title: Text(tr('Gastos para el SRI'))),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Row(
                  children: [
                    IconButton(
                      tooltip: tr('Año anterior'),
                      onPressed:
                          _year > firstSriYear ? () => _show(_year - 1) : null,
                      icon: const Icon(Icons.chevron_left),
                    ),
                    Expanded(
                      child: Text('$_year',
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                              fontSize: 20, fontWeight: FontWeight.bold)),
                    ),
                    IconButton(
                      tooltip: tr('Año siguiente'),
                      onPressed:
                          _year < today.year ? () => _show(_year + 1) : null,
                      icon: const Icon(Icons.chevron_right),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                ...ref.watch(sriExpensesProvider(_year)).when(
                      data: (all) => _content(all, today),
                      loading: () =>
                          const [Center(child: CircularProgressIndicator())],
                      error: (error, _) => [
                        Text(
                            error is CashActionException
                                ? error.message
                                : '$error',
                            textAlign: TextAlign.center),
                        const SizedBox(height: 8),
                        FilledButton.tonal(
                            onPressed: () => ref.invalidate(sriExpensesProvider),
                            child: Text(tr('Intentar otra vez'))),
                      ],
                    ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _content(List<TxItem> all, DateTime today) {
    // Dos personas pueden llamarse igual. Quien ya no está en el hogar conserva su nombre en lo que anotó.
    final members = ref.watch(householdMembersProvider);
    String personOf(TxItem t) =>
        authorOf(t, members) ?? '${t.memberId} ${t.memberName}';
    final people = {for (final t in all) personOf(t): t.memberName};
    // Alguien pudo corregir su último gasto con esta pantalla abierta.
    final person = people.containsKey(_person) ? _person : null;
    final summary = SriSummary(
        _year,
        [
          for (final t in all)
            if (person == null || personOf(t) == person) t
        ],
        ref.watch(sriSettingsProvider));
    final empty = emptyMonths(all, _year, today);
    return [
      if (people.length > 1) ...[
        DropdownButtonFormField<String?>(
          // Este campo solo mira su valor al crearse, y otro año vuelve a empezar con todo el hogar.
          key: ValueKey((_year, person == _person)),
          initialValue: person,
          isExpanded: true,
          decoration: InputDecoration(
              labelText: tr('Persona'),
              helperText: tr('Cada persona presenta su propio anexo, con sus facturas.'),
              helperMaxLines: 3),
          items: [
            DropdownMenuItem(value: null, child: Text(tr('Todo el hogar'))),
            for (final MapEntry(:key, :value) in people.entries.toList()
              ..sort((a, b) => a.value.compareTo(b.value)))
              DropdownMenuItem(
                  value: key,
                  child: Text(value, overflow: TextOverflow.ellipsis)),
          ],
          onChanged: (person) => setState(() => _person = person),
        ),
        const SizedBox(height: 14),
      ],
      _LimitCard(summary),
      if (empty > 0)
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(empty == 1
                    ? tr('Hay un mes de {} sin gastos anotados. Puedes traerlos de tu banco.', [_year])
                    : tr('Hay {} meses de {} sin gastos anotados. Puedes traerlos de tu banco.', [empty, _year])),
                TextButton.icon(
                  onPressed: _import,
                  icon: const Icon(Icons.upload_file, size: 18),
                  label: Text(tr('Traer movimientos del banco')),
                ),
              ],
            ),
          ),
        ),
      for (final types in const [
        [SriType.unclear],
        null, // Los que cuentan, aunque estén en cero
        [SriType.none]
      ])
        if (types == null || summary.of(types.single).isNotEmpty)
          Card(
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                for (final type in types ?? SriType.counted)
                  _TypeTile(summary, type)
              ],
            ),
          ),
      _FilingCard(summary),
    ];
  }
}

/// Un texto con un monto al final de la línea, o debajo si no cabe.
class _Line extends StatelessWidget {
  final String text;
  final double amount;
  final TextStyle? style;
  const _Line(this.text, this.amount, [this.style]);

  @override
  Widget build(BuildContext context) => SizedBox(
        width: double.infinity,
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          spacing: 8,
          children: [
            Text(text, style: style),
            Text(currency.format(amount), style: style),
          ],
        ),
      );
}

/// Cuánto falta para el tope, y de qué depende.
class _LimitCard extends ConsumerWidget {
  final SriSummary summary;
  const _LimitCard(this.summary);

  static String _range(({double least, double most}) range) {
    final (least, most) =
        (currency.format(range.least), currency.format(range.most));
    return least == most ? least : tr('entre {} y {}', [least, most]);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(sriSettingsProvider);
    void change(SriSettings settings) =>
        ref.read(sriSettingsProvider.notifier).change(settings);
    final year = summary.year, limit = summary.limit;
    final withoutVat = summary.withoutVat();
    final isReached = withoutVat.least >= limit;
    final small =
        TextStyle(fontSize: 12, color: context.scheme.onSurfaceVariant);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
                tr('Llevas {} de un tope de {}', [currency.format(summary.paid()), currency.format(limit)]),
                style:
                    const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            const SizedBox(height: 10),
            LinearProgressIndicator(
              value: min(1, withoutVat.most / limit),
              minHeight: 8,
              color: isReached ? context.cashColors.done : null,
              borderRadius: BorderRadius.circular(5),
            ),
            const SizedBox(height: 10),
            Text([
              tr('Sin el IVA, que no cuenta, son {}.', [_range(withoutVat)]),
              if (isReached)
                tr('Ya llegaste al tope: más gastos no suben la rebaja.')
              else if (withoutVat.most >= limit)
                tr('Puede que ya llegues al tope.')
              else
                tr('Te faltan al menos {} para llegar al tope.', [currency.format(limit - withoutVat.most)]),
            ].join(' ')),
            const SizedBox(height: 10),
            Text(tr('Rebaja estimada: {}', [_range(summary.rebate)]),
                style: const TextStyle(fontWeight: FontWeight.bold)),
            const SizedBox(height: 4),
            Text(
                tr('Es lo que baja tu impuesto a la renta. Con ingresos gravados de hasta {} en {} no se paga ese impuesto, así que no hay nada que rebajar.', [currency.format(sriTaxFreeIncome(year)), year]),
                style: small),
            const SizedBox(height: 16),
            DropdownButtonFormField<int>(
              initialValue: settings.dependents,
              isExpanded: true,
              decoration: InputDecoration(
                  labelText: tr('Cargas familiares'),
                  helperText: tr('Tu pareja, tus padres y tus hijos de hasta 21 años o con discapacidad, si dependen de ti y no tienen ingresos gravados.'),
                  helperMaxLines: 8),
              items: [
                for (var n = 0; n <= 5; n++)
                  DropdownMenuItem(
                      value: n,
                      child: Text(switch (n) {
                        0 => tr('Ninguna'),
                        5 => tr('5 o más'),
                        _ => '$n'
                      })),
              ],
              onChanged: (n) => change(settings.copyWith(dependents: n)),
            ),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              title: Text(
                  tr('Tú o una carga tiene una discapacidad o una enfermedad catastrófica, rara o huérfana'),
                  style: const TextStyle(fontSize: 14)),
              value: settings.hasDisability,
              onChanged: (on) => change(settings.copyWith(hasDisability: on)),
            ),
            if (year > lastSriYear)
              Text(
                  tr('Es el tope de {}. El de {} depende de la canasta básica de enero, que se publica en febrero.', [lastSriYear, year]),
                  style: small),
          ],
        ),
      ),
    );
  }
}

/// Un tipo con su total. Al abrirlo, qué entra en él y los gastos que tiene.
class _TypeTile extends StatelessWidget {
  final SriSummary summary;
  final SriType type;
  const _TypeTile(this.summary, this.type);

  @override
  Widget build(BuildContext context) => ExpansionTile(
        // Sigue abierto al volver a esta parte de la lista.
        key: PageStorageKey(type),
        shape: const Border(),
        expandedCrossAxisAlignment: CrossAxisAlignment.start,
        title: _Line(
            type.label,
            summary.paid(type),
            TextStyle(
                fontWeight: FontWeight.bold,
                color:
                    type == SriType.unclear ? context.cashColors.waiting : null)),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Text(type.help,
                style: TextStyle(
                    fontSize: 12, color: context.scheme.onSurfaceVariant)),
          ),
          for (final group in summary.of(type))
            ListTile(
              title: _Line(group.name, group.total),
              subtitle: Text(
                  group.items.length == 1
                      ? _day.format(group.items.single.date)
                      : tr('{} gastos, el último el {}', [group.items.length, _day.format(group.items.first.date)]),
                  style: const TextStyle(fontSize: 12)),
              onTap: () => showAdaptiveSheetOrDialog(
                  context: context,
                  child: _TypePicker(group, summary.sameCategory(group))),
            ),
        ],
      );
}

/// Elige el tipo de los gastos que se llaman como [group]. Si la persona quiere, también el de [others].
class _TypePicker extends ConsumerStatefulWidget {
  final SriGroup group;
  final List<SriGroup> others;
  const _TypePicker(this.group, this.others);
  @override
  ConsumerState<_TypePicker> createState() => _TypePickerState();
}

class _TypePickerState extends ConsumerState<_TypePicker> {
  bool _withOthers = false;

  void _choose(SriType type) {
    final group = widget.group;
    ref.read(sriSettingsProvider.notifier).change(
        ref.read(sriSettingsProvider).copyWith(
            texts: {group.key: type},
            categories: {if (_withOthers) group.category: type}));
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final group = widget.group, others = widget.others;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(tr('¿En qué tipo va "{}"?', [group.name]),
            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
        if (others.isNotEmpty)
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            title: Text(tr('También los demás de "{}"', [trFilled(group.category)])),
            subtitle: Text([
              for (final g in others.take(6)) g.name,
              if (others.length > 6) '…'
            ].join(', ')),
            value: _withOthers,
            onChanged: (on) => setState(() => _withOthers = on!),
          ),
        for (final type in [...SriType.counted, SriType.none])
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(type.label),
            subtitle: Text(type.help),
            selected: type == group.type,
            trailing: type == group.type ? const Icon(Icons.check) : null,
            onTap: () => _choose(type),
          ),
      ],
    );
  }
}

/// Qué hacer con esto, y el archivo para hacerlo.
class _FilingCard extends ConsumerWidget {
  final SriSummary summary;
  const _FilingCard(this.summary);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final year = summary.year;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(tr('Antes de presentarlo'),
                style:
                    const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
            for (final note in [
              tr('Solo sirven las facturas a tu nombre, o al de tu pareja, tus padres o tus hijos que dependen de ti. Las de "Consumidor final" no cuentan.'),
              tr('El anexo de {} se presenta en febrero de {} en SRI en Línea: Anexos, Anexo de Gastos Personales en línea. El día depende del noveno dígito de tu cédula.', [year, year + 1]),
              tr('Ahí ya aparecen muchas de tus facturas electrónicas. Compáralas con esta lista: {} no envía nada al SRI.', [appName]),
              tr('Si tienes un empleador, estos totales te sirven también para la proyección de gastos que le entregas.'),
            ])
              Padding(
                  padding: const EdgeInsets.only(top: 10), child: Text(note)),
            const SizedBox(height: 14),
            Builder(
              builder: (button) => OutlinedButton.icon(
                onPressed: summary.groups.isEmpty
                    ? null
                    : () => runAction(
                        button,
                        () => ref.read(saveFileProvider)(
                            button,
                            '${appName.toLowerCase()}-gastos-personales-$year.xlsx',
                            writeSpreadsheet(summary.sheets),
                            spreadsheetType)),
                icon: const Icon(Icons.table_view_outlined, size: 18),
                label: Text(tr('Guardar en Excel')),
              ),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: () => openLink(context, _sriOnline),
              icon: const Icon(Icons.open_in_new, size: 18),
              label: Text(tr('Abrir SRI en Línea')),
            ),
          ],
        ),
      ),
    );
  }
}
