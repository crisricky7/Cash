import 'models.dart';
import 'money.dart';

// ============================================================================
// CUENTAS DEL HOGAR: MESES, VENCIMIENTOS, PRESUPUESTOS Y REPARTO
// ============================================================================
const smallExpense = 15.0;

double _cents(double value) => (value * 100).round() / 100;

class MonthSummary {
  final DateTime month; // El día 1
  final double income;
  final double expense;
  final Map<String, double> expenseByCategory;
  final int smallCount;
  final double smallTotal;

  const MonthSummary(this.month,
      {this.income = 0,
      this.expense = 0,
      this.expenseByCategory = const {},
      this.smallCount = 0,
      this.smallTotal = 0});

  double get balance => _cents(income - expense);
  bool get isEmpty => income == 0 && expense == 0;

  MonthSummary plus(MonthSummary other) => MonthSummary(month,
      income: _cents(income + other.income),
      expense: _cents(expense + other.expense),
      expenseByCategory: {
        ...expenseByCategory,
        for (final e in other.expenseByCategory.entries)
          e.key: _cents((expenseByCategory[e.key] ?? 0) + e.value)
      },
      smallCount: smallCount + other.smallCount,
      smallTotal: _cents(smallTotal + other.smallTotal));
}

/// Los [count] meses que terminan en [last], sin los primeros que no tienen movimientos. Siempre incluye [last].
List<MonthSummary> summarizeMonths(
    List<TxItem> movements, DateTime last, int count) {
  final byMonth = <DateTime, List<TxItem>>{};
  for (final t in movements) {
    if (t.type == 3) continue;
    byMonth.putIfAbsent(DateTime(t.date.year, t.date.month), () => []).add(t);
  }
  final months = [
    for (var i = count - 1; i >= 0; i--)
      _summarize(DateTime(last.year, last.month - i),
          byMonth[DateTime(last.year, last.month - i)] ?? const [])
  ];
  final first = months.indexWhere((m) => !m.isEmpty);
  return first < 0 ? [months.last] : months.sublist(first);
}

MonthSummary _summarize(DateTime month, List<TxItem> movements) {
  var income = 0.0, expense = 0.0, smallTotal = 0.0;
  var smallCount = 0;
  final byCategory = <String, double>{};
  for (final t in movements) {
    if (t.type == 1) {
      income += t.amount;
      continue;
    }
    expense += t.amount;
    byCategory.update(t.categoryName, (v) => v + t.amount,
        ifAbsent: () => t.amount);
    if (t.amount <= smallExpense) {
      smallCount++;
      smallTotal += t.amount;
    }
  }
  return MonthSummary(month,
      income: _cents(income),
      expense: _cents(expense),
      expenseByCategory: byCategory.map((k, v) => MapEntry(k, _cents(v))),
      smallCount: smallCount,
      smallTotal: _cents(smallTotal));
}

/// Suma a los meses del servidor los movimientos que aún no incluye. El servidor decide en qué mes cae cada movimiento,
/// según la hora del hogar. Si no respondió todavía por el mes actual, este sale de [movements].
List<MonthSummary> mergeMonths(
    List<MonthSummary> server, List<TxItem> movements, DateTime now) {
  final byMonth = {for (final m in server) m.month: m};
  final current = DateTime(now.year, now.month);
  byMonth[current] ??= summarizeMonths(
          movements.where((t) => !t.isExtra).toList(), now, 1)
      .single;
  for (final m in summarizeMonths(
      movements.where((t) => t.isExtra).toList(), now, 12)) {
    byMonth[m.month] = byMonth[m.month]?.plus(m) ?? m;
  }
  final months = byMonth.values.toList()
    ..sort((a, b) => a.month.compareTo(b.month));
  final first = months.indexWhere((m) => !m.isEmpty);
  return first < 0 ? [months.last] : months.sublist(first);
}

/// El día [day] de este mes, o el último día si el mes es más corto.
DateTime dueDateIn(DateTime month, int day) {
  final lastDay = DateTime(month.year, month.month + 1, 0).day;
  return DateTime(month.year, month.month, day < lastDay ? day : lastDay);
}

/// Un pago fijo, una cuota, una tarjeta o una deuda que falta pagar este mes, o un ingreso fijo o un préstamo que
/// falta recibir.
class DuePayment {
  final String title;
  final double amount;
  final DateTime date;
  final RecurringBillModel? bill;
  final CreditInstallmentModel? installment;
  final AccountModel? loan; // O una tarjeta
  const DuePayment(this.title, this.amount, this.date,
      {this.bill, this.installment, this.loan});

  bool get isIncome => bill?.isIncome ?? (loan != null && loan!.balance > 0);

  /// Negativo si ya venció.
  int daysFrom(DateTime now) => DateTime.utc(date.year, date.month, date.day)
      .difference(DateTime.utc(now.year, now.month, now.day))
      .inDays;
}

/// Los préstamos, las deudas y las tarjetas que tienen fecha y no están saldados.
List<DuePayment> loanPayments(List<AccountModel> loans) => [
      for (final l in loans)
        if ((l.isCard ? l.money : l.balance) != 0 && l.dueDate != null)
          DuePayment(
              l.isCard
                  ? l.name.toLowerCase().contains('tarjeta')
                      ? l.name
                      : 'Tarjeta ${l.name}'
                  : l.balance > 0
                      ? 'Préstamo a ${l.name}'
                      : 'Deuda con ${l.name}',
              l.balance.abs(),
              l.dueDate!,
              loan: l)
    ];

/// El mismo día del mes siguiente, o del primero que no ha pasado.
DateTime nextMonthly(DateTime date, DateTime now) {
  var next = date;
  for (var i = 1; i == 1 || next.isBefore(DateTime(now.year, now.month, now.day)); i++) {
    next = dueDateIn(DateTime(date.year, date.month + i), date.day);
  }
  return next;
}

/// La fecha de una tarjeta después de un pago del día [paid]. Uno de más de 15 días antes era del mes anterior.
DateTime dueAfterPayment(DateTime due, DateTime paid) =>
    paid.isBefore(DateTime(due.year, due.month, due.day - 15))
        ? due
        : nextMonthly(due, paid);

/// Cuándo se paga [card]. Si su fecha pasó y todo lo que debe es posterior, no está atrasada: toca el mes siguiente.
DateTime? cardDueDate(AccountModel card, List<TxItem> movements, DateTime now) {
  final first = card.dueDate;
  if (first == null) return null;
  // Lo que se compró después de [day], que se paga más tarde.
  double boughtAfter(DateTime day) => movements
      .where((t) =>
          t.type != 1 &&
          t.accountName == card.name &&
          !t.date.isBefore(DateTime(day.year, day.month, day.day + 1)))
      .fold(0.0, (s, t) => s + t.amount);
  var due = first;
  for (var i = 1;
      due.isBefore(DateTime(now.year, now.month, now.day)) &&
          _cents(0 - card.balance) <= _cents(boughtAfter(due));
      i++) {
    due = dueDateIn(DateTime(first.year, first.month + i), first.day);
  }
  return due;
}

/// Una deuda con fecha de un mes anterior sigue aquí hasta que se pague.
List<DuePayment> duePayments(
    List<RecurringBillModel> bills,
    List<CreditInstallmentModel> installments,
    List<TxItem> movements,
    DateTime now,
    {List<AccountModel> loans = const []}) {
  final paidInstallments = transactionsInMonth(movements, now)
      .map((t) => t.installmentId)
      .whereType<String>()
      .toSet();
  return [
    for (final b in bills)
      if (b.isDueIn(now) && !b.isPaidIn(now))
        DuePayment(b.title, b.amount, dueDateIn(now, b.dueDay), bill: b),
    for (final i in installments)
      if (i.paidMonths < i.totalMonths && !paidInstallments.contains(i.id))
        DuePayment(
            '${i.description} (cuota ${i.paidMonths + 1}/${i.totalMonths})',
            i.nextQuota,
            dueDateIn(now, i.paymentDueDay),
            installment: i),
    ...loanPayments(loans)
        .where((p) => p.date.isBefore(DateTime(now.year, now.month + 1))),
  ]..sort((a, b) => a.date.compareTo(b.date));
}

/// La próxima fecha en que toca [bill], sin contar los meses que ya se pagaron.
DateTime nextDueDate(RecurringBillModel bill, DateTime now) {
  for (var i = 0;; i++) {
    final month = DateTime(now.year, now.month + i);
    if (bill.isDueIn(month) && !bill.isPaidIn(month)) {
      return dueDateIn(month, bill.dueDay);
    }
  }
}

/// Lo que no es de cada mes, o un préstamo, que toca dentro de 30 días, pero no este mes, para juntar el dinero a tiempo.
List<DuePayment> comingPayments(
        List<RecurringBillModel> bills, DateTime now,
        {List<AccountModel> loans = const []}) =>
    [
      for (final b in bills)
        if (b.everyMonths > 1 && !b.isDueIn(now))
          DuePayment(b.title, b.amount, nextDueDate(b, now), bill: b),
      ...loanPayments(loans)
          .where((p) => !p.date.isBefore(DateTime(now.year, now.month + 1))),
    ].where((p) => p.daysFrom(now) <= 30).toList()
      ..sort((a, b) => a.date.compareTo(b.date));

/// Los movimientos de este mes que pueden ser el pago de [bill], porque se llaman parecido o tienen su monto.
List<TxItem> possiblePayments(
        RecurringBillModel bill, List<TxItem> movements, DateTime now) =>
    transactionsInMonth(movements, now)
        .where((t) =>
            t.type == (bill.isIncome ? 1 : 2) &&
            t.billId == null &&
            t.installmentId == null &&
            (_cents(t.amount) == _cents(bill.amount) ||
                SmartInputParser.shareWord(t.description, bill.title)))
        .toList();

class BudgetAlert {
  final CategoryModel category;
  final double spent;
  const BudgetAlert(this.category, this.spent);

  bool get isOver => spent > category.monthlyBudget;
  double get difference => _cents((category.monthlyBudget - spent).abs());
}

/// Las categorías que ya usaron el 85% de su presupuesto o más. Primero las que más se pasan.
List<BudgetAlert> budgetAlerts(
    List<CategoryModel> categories, MonthSummary month) {
  double used(BudgetAlert a) => a.spent / a.category.monthlyBudget;
  return [
    for (final c in categories)
      if (c.type == 2 && c.monthlyBudget > 0)
        BudgetAlert(c, month.expenseByCategory[c.name] ?? 0)
  ].where((a) => used(a) >= 0.85).toList()
    ..sort((a, b) => used(b).compareTo(used(a)));
}

/// Quién de [members] hizo [t], por su id. Null si no se sabe, o si ya no está en el hogar.
String? authorOf(TxItem t, List<HouseholdMember> members) {
  final author = members.where((m) => m.id == t.memberId).firstOrNull;
  if (author != null && author.name == t.memberName) return author.id;
  // Lo copiado de un dispositivo lleva el id de quien lo copió y el nombre de quien gastó.
  final named = members.where((m) => m.name == t.memberName).toList();
  final byName = t.memberId == null || author != null;
  return byName && named.length == 1 ? named.single.id : null;
}

/// Los gastos de cada persona del hogar, por su id. Los de quien ya no está no cuentan.
Map<String, double> spentByMember(
    List<HouseholdMember> members, List<TxItem> movements) {
  final spent = {for (final m in members) m.id: 0.0};
  for (final t in movements) {
    if (t.type != 2) continue;
    final id = authorOf(t, members);
    if (spent.containsKey(id)) spent[id!] = _cents(spent[id]! + t.amount);
  }
  return spent;
}

/// [from] y [to] son las claves que recibió [settleUp].
class Settlement {
  final String from;
  final String to;
  final double amount;
  const Settlement(this.from, this.to, this.amount);
}

/// Quién debe pagar a quién para que todas las personas pongan lo mismo, con pocos pagos.
List<Settlement> settleUp(Map<String, double> spentByMember) {
  if (spentByMember.length < 2) return const [];
  final spent = {
    for (final e in spentByMember.entries) e.key: (e.value * 100).round()
  };
  final total = spent.values.fold(0, (s, v) => s + v);
  final share = total ~/ spent.length;
  var extra = total % spent.length;
  // Los centavos que no se pueden dividir quedan a cargo de quienes más pagaron, para no crear deudas de un centavo.
  final order = spent.entries.toList()
    ..sort((a, b) => b.value.compareTo(a.value));
  final balances = [
    for (final e in order) (e.key, e.value - share - (extra-- > 0 ? 1 : 0))
  ];
  final creditors = balances.where((b) => b.$2 > 0).toList();
  final debtors = balances.where((b) => b.$2 < 0).toList().reversed;
  final result = <Settlement>[];
  var c = 0;
  var pending = creditors.isEmpty ? 0 : creditors[0].$2;
  for (final (name, balance) in debtors) {
    var debt = -balance;
    while (debt > 0) {
      final paid = debt < pending ? debt : pending;
      result.add(Settlement(name, creditors[c].$1, paid / 100));
      debt -= paid;
      pending -= paid;
      if (pending == 0 && ++c < creditors.length) pending = creditors[c].$2;
    }
  }
  return result;
}
