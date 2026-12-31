import 'package:intl/intl.dart';

// ============================================================================
// MODELOS DE DATOS CON SERIALIZACIÓN JSON
// ============================================================================
class RegisteredUser {
  final String id;
  final String fullName;
  final String email;
  final String passwordHash;
  final String role;
  final String? recoveryCodeHash; // Solo en una cuenta del dispositivo

  RegisteredUser({
    required this.id,
    required this.fullName,
    required this.email,
    required this.passwordHash,
    required this.role,
    this.recoveryCodeHash,
  });

  RegisteredUser copyWith({String? passwordHash, String? recoveryCodeHash}) =>
      RegisteredUser(
        id: id,
        fullName: fullName,
        email: email,
        passwordHash: passwordHash ?? this.passwordHash,
        role: role,
        recoveryCodeHash: recoveryCodeHash ?? this.recoveryCodeHash,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'fullName': fullName,
        'email': email,
        'passwordHash': passwordHash,
        'role': role,
        'recoveryCodeHash': recoveryCodeHash,
      };

  factory RegisteredUser.fromJson(Map<String, dynamic> j) => RegisteredUser(
        id: j['id'] ?? '',
        fullName: j['fullName'] ?? '',
        email: j['email'] ?? '',
        passwordHash: j['passwordHash'] ?? '',
        role: j['role'] ?? 'Usuario',
        recoveryCodeHash: j['recoveryCodeHash'],
      );
}

const maxHouseholdMembers = 7;

class HouseholdMember {
  final String id;
  final String name;
  final String email;
  final bool isOwner;

  HouseholdMember({
    required this.id,
    required this.name,
    required this.email,
    this.isOwner = false,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'email': email,
        'isOwner': isOwner,
      };

  factory HouseholdMember.fromJson(Map<String, dynamic> j) => HouseholdMember(
        id: j['id'] ?? '',
        name: j['name'] ?? '',
        email: j['email'] ?? '',
        isOwner: j['isOwner'] ?? false,
      );
}

class EmailInvitation {
  final String id;
  final String invitedName;
  final String invitedEmail;
  final String token;

  EmailInvitation({
    required this.id,
    required this.invitedName,
    required this.invitedEmail,
    required this.token,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'invitedName': invitedName,
        'invitedEmail': invitedEmail,
        'token': token,
      };

  factory EmailInvitation.fromJson(Map<String, dynamic> j) => EmailInvitation(
        id: j['id'] ?? '',
        invitedName: j['invitedName'] ?? '',
        invitedEmail: j['invitedEmail'] ?? '',
        token: j['token'] ?? '',
      );
}

class AccountModel {
  final String id;
  final String name;
  final String type; // Banco, Billetera Digital, Efectivo, Tarjeta de Crédito, Ahorro, Cooperativa
  final double balance;
  final DateTime? dueDate; // Cuándo se debe pagar un préstamo o una tarjeta

  /// Lo que otra persona debe al hogar (saldo positivo) o lo que el hogar le debe (negativo). Lleva el nombre de
  /// esa persona. Así prestar y abonar son transferencias, y no cuentan como gasto ni como ingreso.
  static const loanType = 'Préstamo';
  bool get isLoan => type == loanType;

  /// El saldo de una tarjeta es lo que se debe, en negativo. Pagarla es una transferencia: las compras ya
  /// se anotaron como gastos.
  static const cardType = 'Tarjeta de Crédito';
  bool get isCard => type == cardType;

  /// Lo que suma al dinero del hogar. Lo que una tarjeta tiene a favor no cuenta, porque suele ser su cupo.
  double get money => isCard && balance > 0 ? 0 : balance;

  AccountModel({
    required this.id,
    required this.name,
    required this.type,
    required this.balance,
    this.dueDate,
  });

  AccountModel copyWith({String? name, String? type, double? balance}) => AccountModel(
        id: id,
        name: name ?? this.name,
        type: type ?? this.type,
        balance: balance ?? this.balance,
        dueDate: dueDate,
      );

  AccountModel withDueDate(DateTime? date) =>
      AccountModel(id: id, name: name, type: type, balance: balance, dueDate: date);

  /// Como "2026-12-25", sin hora ni zona.
  static String? dateText(DateTime? date) => date == null
      ? null
      : '${'${date.year}'.padLeft(4, '0')}-${'${date.month}'.padLeft(2, '0')}-${'${date.day}'.padLeft(2, '0')}';

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'type': type,
        'balance': balance,
        if (dueDate != null) 'dueDate': dateText(dueDate),
      };

  factory AccountModel.fromJson(Map<String, dynamic> j) => AccountModel(
        id: j['id'] ?? '',
        name: j['name'] ?? '',
        type: j['type'] ?? 'Banco',
        balance: (j['balance'] as num?)?.toDouble() ?? 0.0,
        dueDate: DateTime.tryParse(j['dueDate'] ?? ''),
      );
}

class CategoryModel {
  final String id;
  final String name;
  final int type; // 1 = Ingreso, 2 = Gasto
  final double monthlyBudget;
  final String bucket503020;

  CategoryModel({
    required this.id,
    required this.name,
    required this.type,
    required this.monthlyBudget,
    this.bucket503020 = 'Necesidades (50%)',
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'type': type,
        'monthlyBudget': monthlyBudget,
        'bucket503020': bucket503020,
      };

  factory CategoryModel.fromJson(Map<String, dynamic> j) => CategoryModel(
        id: j['id'] ?? '',
        name: j['name'] ?? '',
        type: j['type'] ?? 2,
        monthlyBudget: (j['monthlyBudget'] as num?)?.toDouble() ?? 0.0,
        bucket503020: j['bucket503020'] ?? 'Necesidades (50%)',
      );
}

class TxItem {
  final String id;
  final String description;
  final double amount;
  final int type; // 1 = Ingreso, 2 = Gasto, 3 = Transferencia / Recarga
  final String categoryName;
  final String accountName;
  final String? destinationAccountName;
  final String memberName;
  final String? memberId; // Solo en un hogar compartido, donde dos personas pueden llamarse igual
  final DateTime date;
  final String? billId; // Pago fijo que cubre este movimiento
  final String? installmentId; // Diferido cuya cuota paga este movimiento
  final bool isPending; // Anotado aquí, todavía no llega al servidor
  final bool isExtra; // No está en lo último que respondió el servidor, aunque ya lo tenga
  final String? sendError; // Por qué el servidor no lo aceptó

  TxItem({
    required this.id,
    required this.description,
    required this.amount,
    required this.type,
    required this.categoryName,
    required this.accountName,
    this.destinationAccountName,
    required this.memberName,
    this.memberId,
    DateTime? date,
    this.billId,
    this.installmentId,
    this.isPending = false,
    this.isExtra = false,
    this.sendError,
  }) : date = date ?? DateTime.now();

  TxItem withId(String id) => copyWith(id: id);

  TxItem copyWith(
          {String? id,
          String? memberId,
          String? categoryName,
          String? accountName,
          String? destinationAccountName,
          String? billId}) =>
      TxItem(
        id: id ?? this.id,
        description: description,
        amount: amount,
        type: type,
        categoryName: categoryName ?? this.categoryName,
        accountName: accountName ?? this.accountName,
        destinationAccountName:
            destinationAccountName ?? this.destinationAccountName,
        memberName: memberName,
        memberId: memberId ?? this.memberId,
        date: date,
        billId: billId ?? this.billId,
        installmentId: installmentId,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'description': description,
        'amount': amount,
        'type': type,
        'categoryName': categoryName,
        'accountName': accountName,
        'destinationAccountName': destinationAccountName,
        'memberName': memberName,
        'memberId': memberId,
        'date': date.toIso8601String(),
        'billId': billId,
        'installmentId': installmentId,
      };

  factory TxItem.fromJson(Map<String, dynamic> j) => TxItem(
        id: j['id'] ?? '',
        description: j['description'] ?? '',
        amount: (j['amount'] as num?)?.toDouble() ?? 0.0,
        type: j['type'] ?? 2,
        categoryName: j['categoryName'] ?? '',
        accountName: j['accountName'] ?? '',
        destinationAccountName: j['destinationAccountName'],
        memberName: j['memberName'] ?? '',
        memberId: j['memberId'],
        date: DateTime.tryParse(j['date'] ?? '') ?? DateTime.now(),
        billId: j['billId'],
        installmentId: j['installmentId'],
      );
}

class CreditInstallmentModel {
  final String id;
  final String cardName;
  final String description;
  final double totalAmount;
  final int totalMonths;
  final int paidMonths;
  final double paidAmount;
  final int cutOffDay;
  final int paymentDueDay;

  CreditInstallmentModel({
    required this.id,
    required this.cardName,
    required this.description,
    required this.totalAmount,
    required this.totalMonths,
    required this.paidMonths,
    double? paidAmount,
    this.cutOffDay = 15,
    this.paymentDueDay = 2,
  }) : paidAmount = paidAmount ??
            _cents(paidMonths * (totalMonths > 0 ? totalAmount / totalMonths : 0));

  static double _cents(double value) => (value * 100).round() / 100;

  double get monthlyQuota => totalMonths > 0 ? totalAmount / totalMonths : 0.0;
  double get remainingBalance => _cents(totalAmount - paidAmount);

  // Redondea hacia abajo; lo que falta se reparte en las cuotas siguientes y la última cierra el total.
  double get nextQuota {
    final remaining = totalMonths - paidMonths;
    if (remaining <= 0) return 0;
    return ((remainingBalance * 100).round() ~/ remaining) / 100;
  }

  CreditInstallmentModel withPayment(double amount, {bool undo = false}) =>
      CreditInstallmentModel(
        id: id,
        cardName: cardName,
        description: description,
        totalAmount: totalAmount,
        totalMonths: totalMonths,
        paidMonths: paidMonths + (undo ? -1 : 1),
        paidAmount: _cents(paidAmount + (undo ? -amount : amount)),
        cutOffDay: cutOffDay,
        paymentDueDay: paymentDueDay,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'cardName': cardName,
        'description': description,
        'totalAmount': totalAmount,
        'totalMonths': totalMonths,
        'paidMonths': paidMonths,
        'paidAmount': paidAmount,
        'cutOffDay': cutOffDay,
        'paymentDueDay': paymentDueDay,
      };

  factory CreditInstallmentModel.fromJson(Map<String, dynamic> j) =>
      CreditInstallmentModel(
        id: j['id'] ?? '',
        cardName: j['cardName'] ?? '',
        description: j['description'] ?? '',
        totalAmount: (j['totalAmount'] as num?)?.toDouble() ?? 0.0,
        totalMonths: j['totalMonths'] ?? 12,
        paidMonths: j['paidMonths'] ?? 0,
        paidAmount: (j['paidAmount'] as num?)?.toDouble(),
        cutOffDay: j['cutOffDay'] ?? 15,
        paymentDueDay: j['paymentDueDay'] ?? 2,
      );
}

class SavingsGoalModel {
  final String id;
  final String title;
  final double targetAmount;
  final double currentAmount;
  final String deadline;

  SavingsGoalModel({
    required this.id,
    required this.title,
    required this.targetAmount,
    required this.currentAmount,
    required this.deadline,
  });

  double get missing => (targetAmount - currentAmount).clamp(0.0, targetAmount);

  /// Cuánto ahorrar cada mes, contando este, para llegar a la fecha. Null si ya se cumplió o la fecha no sirve.
  double? monthlyNeeded(DateTime today) {
    final date = DateFormat('dd/MM/yyyy').tryParse(deadline);
    if (date == null || missing <= 0) return null;
    if (date.isBefore(DateTime(today.year, today.month, today.day))) return null;
    final months = (date.year - today.year) * 12 + date.month - today.month + 1;
    return (missing / months * 100).ceil() / 100;
  }

  SavingsGoalModel copyWith(
          {String? title,
          double? targetAmount,
          double? currentAmount,
          String? deadline}) =>
      SavingsGoalModel(
        id: id,
        title: title ?? this.title,
        targetAmount: targetAmount ?? this.targetAmount,
        currentAmount: currentAmount ?? this.currentAmount,
        deadline: deadline ?? this.deadline,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'targetAmount': targetAmount,
        'currentAmount': currentAmount,
        'deadline': deadline,
      };

  factory SavingsGoalModel.fromJson(Map<String, dynamic> j) => SavingsGoalModel(
        id: j['id'] ?? '',
        title: j['title'] ?? '',
        targetAmount: (j['targetAmount'] as num?)?.toDouble() ?? 0.0,
        currentAmount: (j['currentAmount'] as num?)?.toDouble() ?? 0.0,
        deadline: j['deadline'] ?? '',
      );
}

class RecurringBillModel {
  final String id;
  final String title;
  final String category;
  final double amount;
  final int dueDay;
  final bool isIncome; // Un ingreso que se repite, como el sueldo
  final String? paidMonth; // Último mes pagado, 'yyyy-MM'
  final int everyMonths; // Uno de [frequencies]
  final int dueMonth; // Un mes en que vence, de 1 a 12. No importa si es de cada mes

  /// Todas dividen el año, así que vence siempre en los mismos meses.
  static const frequencies = [1, 2, 3, 6, 12];

  RecurringBillModel({
    required this.id,
    required this.title,
    required this.category,
    required this.amount,
    required this.dueDay,
    this.isIncome = false,
    this.paidMonth,
    this.everyMonths = 1,
    this.dueMonth = 1,
  });

  static String monthKey(DateTime date) => DateFormat('yyyy-MM').format(date);

  bool isPaidIn(DateTime date) => paidMonth == monthKey(date);

  bool isDueIn(DateTime date) => (date.month - dueMonth) % everyMonths == 0;

  RecurringBillModel copyWith(
          {String? title,
          String? category,
          double? amount,
          int? dueDay,
          int? everyMonths,
          int? dueMonth}) =>
      RecurringBillModel(
        id: id,
        title: title ?? this.title,
        category: category ?? this.category,
        amount: amount ?? this.amount,
        dueDay: dueDay ?? this.dueDay,
        isIncome: isIncome,
        paidMonth: paidMonth,
        everyMonths: everyMonths ?? this.everyMonths,
        dueMonth: dueMonth ?? this.dueMonth,
      );

  RecurringBillModel withPaidMonth(String? month) => RecurringBillModel(
        id: id,
        title: title,
        category: category,
        amount: amount,
        dueDay: dueDay,
        isIncome: isIncome,
        paidMonth: month,
        everyMonths: everyMonths,
        dueMonth: dueMonth,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'category': category,
        'amount': amount,
        'dueDay': dueDay,
        'isIncome': isIncome,
        'paidMonth': paidMonth,
        'everyMonths': everyMonths,
        'dueMonth': dueMonth,
      };

  factory RecurringBillModel.fromJson(Map<String, dynamic> j) => RecurringBillModel(
        id: j['id'] ?? '',
        title: j['title'] ?? '',
        category: j['category'] ?? 'Servicios Básicos',
        amount: (j['amount'] as num?)?.toDouble() ?? 0.0,
        dueDay: j['dueDay'] ?? 15,
        isIncome: j['isIncome'] ?? false,
        paidMonth: j['paidMonth'],
        everyMonths: j['everyMonths'] ?? 1,
        dueMonth: j['dueMonth'] ?? 1,
      );
}
