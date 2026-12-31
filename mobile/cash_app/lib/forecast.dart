import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import 'common_widgets.dart';
import 'language.dart';
import 'models.dart';
import 'money.dart';
import 'planning.dart';
import 'providers.dart';
import 'theme.dart';

// ============================================================================
// PRÓXIMOS 60 DÍAS: LO QUE YA SE SABE QUE VA A ENTRAR Y A SALIR
// ============================================================================
const forecastDays = 60;

double _cents(double value) => (value * 100).round() / 100;

class ForecastStep {
  final DuePayment payment;

  /// El día en que se cuenta. Es hoy para un pago atrasado.
  final DateTime date;

  /// Lo que queda después de este pago.
  final double balance;
  const ForecastStep(this.payment, this.date, this.balance);
}

class Forecast {
  /// El dinero de hoy.
  final double start;
  final List<ForecastStep> steps;

  /// Ingresos que ya debían llegar. No se cuentan, porque no se sabe cuándo llegan.
  final List<DuePayment> late;
  const Forecast(this.start, this.steps, {this.late = const []});

  /// El momento con menos dinero. Null si hoy es cuando menos hay.
  ForecastStep? get lowest {
    ForecastStep? found;
    for (final s in steps) {
      if (s.balance < (found?.balance ?? start)) found = s;
    }
    return found;
  }

  /// El primer pago para el que no alcanza el dinero.
  ForecastStep? get firstShort =>
      steps.where((s) => !s.payment.isIncome && s.balance < 0).firstOrNull;
}

/// Suma y resta a [balance] los pagos fijos, los ingresos fijos, las cuotas, y los préstamos y tarjetas con fecha,
/// en orden.
///
/// Un pago atrasado se cuenta hoy.
Forecast forecast(
    double balance,
    List<RecurringBillModel> bills,
    List<CreditInstallmentModel> installments,
    List<TxItem> movements,
    DateTime now,
    {List<AccountModel> loans = const [],
    int days = forecastDays}) {
  final today = DateTime(now.year, now.month, now.day);
  final end = DateTime(now.year, now.month, now.day + days);
  final thisMonth =
      duePayments(bills, installments, movements, now, loans: loans);
  final payments = [
    ...thisMonth,
    ...loanPayments(loans)
        .where((p) => !p.date.isBefore(DateTime(now.year, now.month + 1))),
  ];

  // Cada cuota futura sale de cómo queda el diferido después de pagar la anterior.
  var pending = [
    for (final i in installments)
      thisMonth.any((p) => p.installment?.id == i.id)
          ? i.withPayment(i.nextQuota)
          : i
  ];
  for (var m = 1; !DateTime(now.year, now.month + m).isAfter(end); m++) {
    final month = DateTime(now.year, now.month + m);
    // Sin movimientos de ese mes, faltan todas sus cuotas.
    payments.addAll(duePayments(bills, pending, const [], month));
    pending = [for (final i in pending) i.withPayment(i.nextQuota)];
  }

  bool isLate(DuePayment p) => p.isIncome && p.date.isBefore(today);
  final dated = [
    for (final p in payments)
      if (!isLate(p))
        (p, p.date.isBefore(today) ? today : p.date)
  ].where((e) => !e.$2.isAfter(end)).toList()
    // El mismo día se cuentan primero los pagos, para avisar aunque el ingreso llegue más tarde.
    ..sort((a, b) {
      final byDate = a.$2.compareTo(b.$2);
      return byDate != 0
          ? byDate
          : (a.$1.isIncome ? 1 : 0) - (b.$1.isIncome ? 1 : 0);
    });
  var left = _cents(balance);
  return Forecast(left, [
    for (final (payment, date) in dated)
      ForecastStep(
          payment,
          date,
          left = _cents(
              left + (payment.isIncome ? payment.amount : -payment.amount)))
  ], late: payments.where(isLate).toList());
}

/// Las tarjetas sin fecha de pago. Lo que se debe en ellas se descuenta desde hoy.
final _undatedCardsProvider = Provider<List<AccountModel>>((ref) => ref
    .watch(moneyAccountsProvider)
    .where((a) => a.isCard && a.dueDate == null)
    .toList());

final forecastProvider = Provider<Forecast>((ref) => forecast(
    [
      ...ref.watch(moneyAccountsProvider).where((a) => !a.isCard),
      ...ref.watch(_undatedCardsProvider),
    ].fold(0.0, (s, a) => s + a.money),
    ref.watch(recurringBillsProvider),
    ref.watch(installmentsProvider),
    ref.watch(transactionsListProvider),
    ref.watch(todayProvider),
    loans: ref.watch(debtsProvider)));

/// El pago de los próximos 30 días para el que no alcanza el dinero.
///
/// Null si el hogar no ha anotado un ingreso fijo: entonces faltaría dinero siempre, y el aviso no diría nada.
final shortPaymentProvider = Provider<ForecastStep?>((ref) {
  if (!ref.watch(recurringBillsProvider).any((b) => b.isIncome)) return null;
  final now = ref.watch(todayProvider);
  final short = ref.watch(forecastProvider).firstShort;
  return short == null ||
          short.date.isAfter(DateTime(now.year, now.month, now.day + 30))
      ? null
      : short;
});

final _day = DateFormat('dd/MM');

/// Cuánto falta, y para qué pago.
String shortText(ForecastStep s) =>
    tr('El {} faltarían {} para pagar {}.', [_day.format(s.date), currency.format(-s.balance), trFilled(s.payment.title)]);

class ForecastCard extends ConsumerStatefulWidget {
  const ForecastCard({super.key});
  @override
  ConsumerState<ForecastCard> createState() => _ForecastCardState();
}

class _ForecastCardState extends ConsumerState<ForecastCard> {
  static const _shown = 5;
  bool _all = false;

  @override
  Widget build(BuildContext context) {
    final plan = ref.watch(forecastProvider);
    final hasIncome =
        ref.watch(recurringBillsProvider).any((b) => b.isIncome);
    final short = plan.firstShort;
    final lowest = plan.lowest;
    final small =
        TextStyle(fontSize: 12, color: context.scheme.onSurfaceVariant);
    final steps = _all ? plan.steps : plan.steps.take(_shown).toList();
    final owed = ref
        .watch(_undatedCardsProvider)
        .fold(0.0, (s, a) => s - a.money);

    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(tr('Próximos {} días', [forecastDays]),
                      style:
                          const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                  const SizedBox(height: 6),
                  if (plan.steps.isEmpty)
                    Text(
                        tr('Anota tus pagos fijos y tu sueldo en Billeteras para ver aquí si te alcanza el dinero.'))
                  else ...[
                    Text(
                      short != null
                          ? shortText(short)
                          : lowest == null
                              ? tr('Te alcanza para todos tus pagos.')
                              : tr('Te alcanza para todos tus pagos. Cuando menos tendrás es el {}: {}.', [_day.format(lowest.date), currency.format(lowest.balance)]),
                      style: TextStyle(
                          fontWeight: FontWeight.w600,
                          color: short != null ? context.scheme.error : null),
                    ),
                    const SizedBox(height: 4),
                    Text(
                        tr('Hoy tienes {}{}. No cuenta los gastos del día a día.{}{}', [currency.format(plan.start), owed == 0 ? '' : tr(', sin los {} que debes en tarjetas', [currency.format(owed)]), plan.late.isEmpty ? '' : tr(' Tampoco cuenta {}, que todavía no llega.', [plan.late.map((p) => trFilled(p.title)).join(', ')]), hasIncome ? '' : tr(' Agrega tu sueldo en Billeteras, con "+ Ingreso Fijo", para contarlo también.')]),
                        style: small),
                  ],
                ],
              ),
            ),
            for (final s in steps)
              ItemTile(
                dense: true,
                leading: Icon(
                    s.payment.isIncome ? Icons.south_west : Icons.north_east,
                    color: s.payment.isIncome
                        ? context.cashColors.income
                        : context.cashColors.expense),
                title: Text(trFilled(s.payment.title),
                    maxLines: 1, overflow: TextOverflow.ellipsis),
                subtitle: Text(
                    tr('{} • Quedan {}', [
                      !s.payment.date.isBefore(s.date)
                          ? _day.format(s.date)
                          : s.payment.installment != null
                              ? tr('Se paga el día {}', [s.payment.date.day])
                              : tr('Atrasado'),
                      currency.format(s.balance)
                    ]),
                    style: s.balance < 0
                        ? TextStyle(color: context.scheme.error)
                        : null),
                trailing: Text(
                    '${s.payment.isIncome ? '+' : '-'}${currency.format(s.payment.amount)}',
                    style: TextStyle(
                        fontWeight: FontWeight.bold,
                        color: s.payment.isIncome
                            ? context.cashColors.income
                            : context.cashColors.expense)),
              ),
            if (plan.steps.length > _shown)
              Align(
                child: TextButton(
                  onPressed: () => setState(() => _all = !_all),
                  child: Text(_all
                      ? tr('Ver menos')
                      : tr('Ver los {}', [plan.steps.length])),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
