import 'package:coin_manager/db/transaction_db_helper.dart';
import 'package:coin_manager/models/transaction.dart' as model;
import 'package:coin_manager/providers/transaction_provider.dart';
import 'package:coin_manager/utilities/functions.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Transactions carry a real time of day, so every date range has to treat its
/// first and last day as whole days rather than as midnight.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  final db = TransactionDBHelper();
  final now = DateTime.now();

  setUp(() => db.openInMemoryDatabaseForTests());
  tearDown(TransactionDBHelper.resetForTests);

  Future<model.Transaction> add(String id, DateTime date, double amount,
      {bool recurring = false}) async {
    final t = model.Transaction.createNew(
        id: id,
        title: id,
        amount: amount,
        categoryId: 1,
        accountId: 1,
        date: date,
        isExpense: true,
        isRecurring: recurring);
    await db.insertTransaction(t);
    return t;
  }

  test('a picked date takes the clock time but keeps one it already has', () {
    final clock = DateTime(2026, 12, 27, 14, 35);
    expect(UtilityFunction.withTimeOf(DateTime(2026, 12, 20), clock),
        DateTime(2026, 12, 20, 14, 35));
    expect(UtilityFunction.withTimeOf(DateTime(2026, 12, 20, 9, 5), clock),
        DateTime(2026, 12, 20, 9, 5));
  });

  test('evening of the last day counts in its own month only', () async {
    // Months that are fully past, so the future-date filter stays out of it.
    final start = DateTime(now.year, now.month - 1);
    final end = DateTime(now.year, now.month, 0);
    await add('last evening', DateTime(end.year, end.month, end.day, 20), 10);
    await add('month before',
        DateTime(start.year, start.month, start.day - 1, 20), 5);

    final provider = TransactionProvider();
    await provider.loadTransactionsFromDB(startDate: start, endDate: end);
    expect(provider.totalExpenses, 10);

    // A wider load (the List tab prefetches neighbours) must not leak in.
    await provider.loadTransactionsFromDB(
        startDate: DateTime(start.year, start.month - 1),
        endDate: end,
        totalsStartDate: start,
        totalsEndDate: end);
    expect(provider.transactions, hasLength(2));
    expect(provider.totalExpenses, 10);
  });

  test('stopping a series keeps an instance from earlier today', () async {
    final t = await add('gym',
        DateTime(now.year, now.month, now.day, 10, 30), 25,
        recurring: true);
    await add('later', DateTime(now.year, now.month, now.day + 3, 10, 30), 25);
    await db.deactivateRecurringSeries(t);
    expect(await db.getTransactionById('gym'), isNotNull);
  });

  test('generated instances keep the time of the original', () async {
    await add('rent', DateTime(now.year, now.month - 1, 5, 9, 15), 100,
        recurring: true);
    await TransactionProvider().checkAndGenerateRecurringTransactions();
    final rows = await db.getTransactions();
    expect(rows.length, 3);
    for (final t in rows) {
      expect((t.date.hour, t.date.minute), (9, 15));
    }
  });
}
