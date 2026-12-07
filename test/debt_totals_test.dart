import 'package:coin_manager/db/debt_db_helper.dart';
import 'package:coin_manager/db/transaction_db_helper.dart';
import 'package:coin_manager/models/debt.dart';
import 'package:coin_manager/models/debt_payment.dart';
import 'package:coin_manager/models/transaction.dart';
import 'package:coin_manager/providers/debt_provider.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart' hide Transaction;

Debt loan(
        {double amount = 100,
        DateTime? due,
        double? rate,
        bool monthly = false}) =>
    Debt.createNew(
      id: 'd',
      title: 'Loan',
      amount: amount,
      debtorName: 'Lender',
      isLiability: true,
      dueDate: due,
      interestRate: rate,
      isRecurring: monthly,
    );

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  setUp(() async {
    await TransactionDBHelper().openInMemoryDatabaseForTests();
    await DebtDBHelper().openInMemoryDatabaseForTests();
  });
  tearDown(() async {
    await TransactionDBHelper.resetForTests();
    await DebtDBHelper.resetForTests();
  });

  test('due today is not overdue, yesterday is', () {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final debt = loan(due: today)..updateStatus();
    expect(debt.status, DebtStatus.active);
    debt.dueDate = DateTime(now.year, now.month, now.day - 1);
    debt.updateStatus();
    expect(debt.status, DebtStatus.overdue);
  });

  test('the Active filter still shows an overdue debt', () async {
    await DebtDBHelper().insertDebt(loan(due: DateTime(2020)));
    final provider = DebtProvider();
    await provider.loadDebtsFromDB();
    expect(provider.overdueDebtCount, 1);
    expect(
        provider.filterByTypeAndStatus(
            isLiability: true, status: DebtStatus.active),
        hasLength(1));
  });

  test('a monthly loan with a rate matches the payoff ledger', () async {
    final db = DebtDBHelper();
    await db.insertDebt(loan(amount: 97255.24, rate: 5, monthly: true));
    for (var i = 0; i < 14; i++) {
      expect(
          await db.recordPayment(DebtPayment.createNew(
              id: 'p$i',
              debtId: 'd',
              amount: 2000,
              paymentDate: DateTime(2025, 7 + i, 15))),
          isTrue);
    }
    final debt = (await db.getDebtById('d'))!;
    expect(debt.getRemainingAmount(), closeTo(74313.58, 0.01));
    expect(debt.interestAccrued, closeTo(5058.34, 0.01));
    expect(debt.getProgressPercentage(), closeTo(23.6, 0.1));
  });

  test('without the monthly switch a rate changes nothing', () async {
    final db = DebtDBHelper();
    await db.insertDebt(loan(rate: 5));
    await db.recordPayment(DebtPayment.createNew(
        id: 'p', debtId: 'd', amount: 40, paymentDate: DateTime.now()));
    expect((await db.getDebtById('d'))!.getRemainingAmount(), 60);
  });

  test('the final payment may include that month of interest', () async {
    final db = DebtDBHelper();
    await db.insertDebt(loan(amount: 1200, rate: 12, monthly: true));
    expect(
        await db.recordPayment(DebtPayment.createNew(
            id: 'p', debtId: 'd', amount: 1212, paymentDate: DateTime.now())),
        isTrue);
    expect((await db.getDebtById('d'))!.status, DebtStatus.paid);
  });

  test('loan rows are left out of expense totals, plain rows are not',
      () async {
    final transactions = TransactionDBHelper();
    for (final id in ['lent', 'groceries']) {
      await transactions.insertTransaction(Transaction.createNew(
          id: id,
          title: id,
          amount: id == 'lent' ? 20 : 7,
          categoryId: 1,
          accountId: 1,
          date: DateTime.now(),
          isExpense: true));
    }
    await DebtDBHelper().insertDebt(loan(amount: 20)..transactionId = 'lent');

    final rows = await transactions.getTransactions();
    expect(rows.singleWhere((t) => t.id == 'lent').excludedFromTotals, isTrue);
    expect(rows.singleWhere((t) => t.id == 'groceries').excludedFromTotals,
        isFalse);
    expect(await transactions.getTotalExpensesByPeriod(), 7);
  });
}
