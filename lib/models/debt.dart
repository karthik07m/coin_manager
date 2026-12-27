import 'debt_payment.dart';

enum DebtStatus { active, paid, overdue }

class Debt {
  final String id;
  String title;
  double amount;
  double amountPaid;
  String debtorName;
  bool isLiability; // true = money I owe, false = money owed to me
  DateTime? dueDate;
  double? interestRate;
  String? notes;
  bool isRecurring; // true if this is a monthly recurring payment
  double? recurringAmount; // fixed monthly amount for recurring debts
  // The transaction that created this debt (loan logged from the
  // transaction form), if any.
  String? transactionId;
  // The account the loan was booked against (money out for lending, money in
  // for borrowing), if any.
  int? accountId;
  DebtStatus status;
  final DateTime createdOn;
  late DateTime modifiedOn;

  /// Interest charged by the payments made so far. Not stored: replayed from
  /// the payment rows whenever a debt is read (see [applyInterest]).
  double interestAccrued = 0;

  /// A monthly loan with a rate charges a month's interest with each payment.
  bool get accruesInterest => isRecurring && (interestRate ?? 0) > 0;

  double get _monthlyRate => accruesInterest ? interestRate! / 1200 : 0;

  /// Largest payment accepted: the balance plus the interest it would charge.
  double get maxPayment => getRemainingAmount() * (1 + _monthlyRate);

  /// Replays [payments] (oldest first) against the principal.
  /// ponytail: one month of interest per recorded payment, so skipped months
  /// charge nothing and two payments in a month charge twice. Accrue by date
  /// if lenders' statements stop matching.
  void applyInterest(List<double> payments) {
    interestAccrued = 0;
    if (!accruesInterest) return;
    // Anything marked paid without a payment row came off the principal.
    var balance =
        amount - (amountPaid - payments.fold<double>(0, (a, b) => a + b));
    for (final payment in payments) {
      if (balance <= 0) break;
      final interest = balance * _monthlyRate;
      interestAccrued += interest;
      balance += interest - payment;
    }
  }

  Debt({
    required this.id,
    required this.title,
    required this.amount,
    required this.amountPaid,
    required this.debtorName,
    required this.isLiability,
    this.dueDate,
    this.interestRate,
    this.notes,
    this.isRecurring = false,
    this.recurringAmount,
    this.transactionId,
    this.accountId,
    required this.status,
    required this.createdOn,
    required this.modifiedOn,
  });

  factory Debt.createNew({
    required String id,
    required String title,
    required double amount,
    required String debtorName,
    required bool isLiability,
    double amountPaid = 0,
    DateTime? dueDate,
    double? interestRate,
    String? notes,
    bool isRecurring = false,
    double? recurringAmount,
    String? transactionId,
    int? accountId,
  }) {
    DateTime now = DateTime.now();
    return Debt(
      id: id,
      title: title,
      amount: amount,
      amountPaid: amountPaid,
      debtorName: debtorName,
      isLiability: isLiability,
      dueDate: dueDate,
      interestRate: interestRate,
      notes: notes,
      isRecurring: isRecurring,
      recurringAmount: recurringAmount,
      transactionId: transactionId,
      accountId: accountId,
      status: DebtStatus.active,
      createdOn: now,
      modifiedOn: now,
    );
  }

  void update({
    required String title,
    required double amount,
    required double amountPaid,
    required String debtorName,
    required bool isLiability,
    DateTime? dueDate,
    double? interestRate,
    String? notes,
    bool? isRecurring,
    double? recurringAmount,
  }) {
    this.title = title;
    this.amount = amount;
    this.amountPaid = amountPaid;
    this.debtorName = debtorName;
    this.isLiability = isLiability;
    this.dueDate = dueDate;
    this.interestRate = interestRate;
    this.notes = notes;
    if (isRecurring != null) this.isRecurring = isRecurring;
    this.recurringAmount = recurringAmount;
    modifiedOn = DateTime.now();

    updateStatus();
  }

  /// What was still owed at [cutoff], replaying [payments] (oldest first).
  /// With every payment counted it equals [getRemainingAmount].
  double remainingAt(DateTime cutoff, List<DebtPayment> payments) {
    // Anything marked paid without a payment row came off the principal.
    var balance = amount -
        (amountPaid - payments.fold<double>(0, (a, p) => a + p.amount));
    for (final payment in payments) {
      if (payment.paymentDate.isAfter(cutoff)) break;
      if (balance > 0) balance += balance * _monthlyRate;
      balance -= payment.amount;
    }
    return balance;
  }

  double getRemainingAmount() {
    return amount + interestAccrued - amountPaid;
  }

  double getProgressPercentage() {
    if (amount == 0) return 0;
    return ((amount - getRemainingAmount()) / amount * 100).clamp(0, 100);
  }

  // Days until dueDate (date-only, ignoring time of day).
  // Negative means overdue by that many days, 0 means due today.
  int? getDaysUntilDue() {
    if (dueDate == null) return null;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final due = DateTime(dueDate!.year, dueDate!.month, dueDate!.day);
    return due.difference(today).inDays;
  }

  void updateStatus() {
    final days = getDaysUntilDue();
    if (getRemainingAmount() <= 0.005) {
      status = DebtStatus.paid;
    } else if (days != null && days < 0) {
      // Due today is not late yet.
      status = DebtStatus.overdue;
    } else {
      status = DebtStatus.active;
    }
  }

  // Convert a Debt into a Map object
  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'title': title,
      'amount': amount,
      'amount_paid': amountPaid,
      'debtor_name': debtorName,
      'is_liability': isLiability ? 1 : 0,
      'due_date': dueDate?.toIso8601String(),
      'interest_rate': interestRate,
      'notes': notes,
      'is_recurring': isRecurring ? 1 : 0,
      'recurring_amount': recurringAmount,
      'transaction_id': transactionId,
      'account_id': accountId,
      'status': status.index,
      'created_on': createdOn.toIso8601String(),
      'modified_on': modifiedOn.toIso8601String(),
    };
  }

  // Create a Debt from a Map object
  factory Debt.fromMap(Map<String, dynamic> map) {
    return Debt(
      id: map['id'],
      title: map['title'],
      amount: map['amount'],
      amountPaid: map['amount_paid'],
      debtorName: map['debtor_name'],
      isLiability: map['is_liability'] == 1,
      dueDate: map['due_date'] != null ? DateTime.parse(map['due_date']) : null,
      interestRate: map['interest_rate'],
      notes: map['notes'],
      isRecurring: (map['is_recurring'] ?? 0) == 1,
      recurringAmount: map['recurring_amount'],
      transactionId: map['transaction_id'],
      accountId: map['account_id'] as int?,
      status: DebtStatus.values[map['status']],
      createdOn: DateTime.parse(map['created_on']),
      modifiedOn: DateTime.parse(map['modified_on']),
    );
  }
}
