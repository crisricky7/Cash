import 'language.dart';
import 'models.dart';
import 'money.dart';

/// Qué movimientos buscar. Lo que es null no filtra.
class MovementFilter {
  /// En la descripción, la categoría o la cuenta. Si es un número, también en el monto.
  final String text;
  final int? type; // Los mismos valores que TxItem.type
  final String? category, account, member;

  /// Primer y último día, incluidos.
  final DateTime? from, to;

  const MovementFilter(
      {this.text = '',
      this.type,
      this.category,
      this.account,
      this.member,
      this.from,
      this.to});

  /// Los del mes de [month].
  MovementFilter.month(DateTime month, {this.category, this.account})
      : text = '',
        type = null,
        member = null,
        from = DateTime(month.year, month.month),
        to = DateTime(month.year, month.month + 1, 0);

  /// Una función que devuelve null quita ese filtro.
  MovementFilter copyWith({
    String? text,
    int? Function()? type,
    String? Function()? category,
    String? Function()? account,
    String? Function()? member,
    (DateTime, DateTime)? Function()? days,
  }) =>
      MovementFilter(
        text: text ?? this.text,
        type: type == null ? this.type : type(),
        category: category == null ? this.category : category(),
        account: account == null ? this.account : account(),
        member: member == null ? this.member : member(),
        from: days == null ? from : days()?.$1,
        to: days == null ? to : days()?.$2,
      );

  bool get isEmpty =>
      text.trim().isEmpty &&
      type == null &&
      category == null &&
      account == null &&
      member == null &&
      from == null &&
      to == null;

  bool matches(TxItem t) {
    if (type != null && t.type != type) return false;
    if (category != null && t.categoryName != category) return false;
    if (account != null &&
        t.accountName != account &&
        t.destinationAccountName != account) {
      return false;
    }
    if (member != null && t.memberName != member) return false;
    if (from case final from? when t.date.isBefore(from)) return false;
    if (to case final to?
        when !t.date.isBefore(DateTime(to.year, to.month, to.day + 1))) {
      return false;
    }
    final wanted = normalizeText(text.trim());
    return wanted.isEmpty ||
        t.amount == parseAmount(text) ||
        [
          t.description,
          t.categoryName,
          t.accountName,
          t.destinationAccountName ?? ''
        ].any((value) =>
            normalizeText('$value\n${trFilled(value)}').contains(wanted));
  }
}

/// Cuántos movimientos cumplen el filtro y cuánto suman, aunque no se hayan traído todos.
class MovementTotals {
  final int count;
  final double income, expense;
  const MovementTotals(this.count, this.income, this.expense);

  factory MovementTotals.of(Iterable<TxItem> items) => MovementTotals(
      items.length, _sum(items, 1), _sum(items, 2));

  MovementTotals operator +(MovementTotals other) => MovementTotals(
      count + other.count, income + other.income, expense + other.expense);

  static double _sum(Iterable<TxItem> items, int type) => items
      .where((t) => t.type == type)
      .fold(0.0, (total, t) => total + t.amount);
}

class MovementPage {
  final List<TxItem> items;

  /// Lo que se envía para pedir la página siguiente. Null en la última.
  final String? next;

  /// Solo en la primera página.
  final MovementTotals? totals;

  /// Sin conexión, solo se buscó en los que ya estaban en el dispositivo.
  final bool isOffline;

  const MovementPage(this.items, {this.next, this.totals, this.isOffline = false});

  /// Todo lo que cumple [filter] en [items], en una sola página.
  factory MovementPage.of(List<TxItem> items, MovementFilter filter,
      {bool isOffline = false}) {
    final found = items.where(filter.matches).toList();
    return MovementPage(found,
        totals: MovementTotals.of(found), isOffline: isOffline);
  }
}

/// Cambia cuando cambia algo de lo que se ve de [items], y no cada vez que el servidor los envía otra vez.
String movementsSignature(List<TxItem> items) => [
      for (final t in items)
        '${t.id}|${t.amount}|${t.date}|${t.description}|${t.categoryName}|${t.accountName}|${t.destinationAccountName}|${t.isPending}|${t.sendError}'
    ].join('\n');
