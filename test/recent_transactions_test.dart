import 'package:coin_manager/db/transaction_db_helper.dart';
import 'package:coin_manager/models/account.dart';
import 'package:coin_manager/models/category.dart' as models;
import 'package:coin_manager/models/transaction.dart';
import 'package:coin_manager/providers/account_provider.dart';
import 'package:coin_manager/providers/category_provider.dart';
import 'package:coin_manager/providers/debt_provider.dart';
import 'package:coin_manager/providers/settings_provider.dart';
import 'package:coin_manager/providers/transaction_provider.dart';
import 'package:coin_manager/screens/all_transactions_screen.dart';
import 'package:coin_manager/widgets/recent_transactions_widget.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart' hide Transaction;

class _Accounts extends AccountProvider {
  @override
  List<Account> get accounts => [
        Account(
          id: 1,
          name: 'Euro card',
          icon: 'payment',
          color: '#F44336',
          currency: 'EUR',
          initialBalance: 0,
          currentBalance: 0,
          createdOn: DateTime(2026),
          modifiedOn: DateTime(2026),
        )
      ];
  @override
  Account? getAccountById(int id) => id == 1 ? accounts.first : null;
  @override
  Future<void> loadAccounts() async {}
}

/// Only an income category exists; the one expenses used was deleted.
class _Categories extends CategoryProvider {
  final salary = models.Category.fromMap({
    'id': 1,
    'name': 'Salary',
    'icon': 'assets/categories/other.png',
    'isExpense': 0,
  });
  @override
  List<models.Category> get categories => [salary];
  @override
  Map<int, models.Category> get categoryMap => {1: salary};
  @override
  Future<void> fetchAllCategories() async {}
}

class _Transactions extends TransactionProvider {
  void changed() => notifyListeners();
  @override
  Future<void> loadTransactionsFromDB({
    bool? isExpense,
    DateTime? startDate,
    DateTime? endDate,
    DateTime? totalsStartDate,
    DateTime? totalsEndDate,
  }) async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  final now = DateTime.now();
  final helper = TransactionDBHelper();
  late _Transactions provider;

  setUp(() async {
    await TransactionDBHelper.resetForTests();
    final db = await helper.openInMemoryDatabaseForTests();
    await db.delete('transactions');
    provider = _Transactions();
  });
  tearDown(TransactionDBHelper.resetForTests);

  Future<void> add(String title, DateTime date, {int category = 99}) =>
      helper.insertTransaction(Transaction(
        id: '$title$date',
        amount: 40,
        categoryId: category,
        accountId: 1,
        title: title,
        date: date,
        isExpense: true,
        createdOn: date,
        modifiedOn: date,
      ));

  Future<void> settle(WidgetTester tester) async {
    // Real time for the database, then a frame for the result.
    await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
  }

  Future<void> show(WidgetTester tester, DateTime month) async {
    SharedPreferences.setMockInitialValues({});
    final settings = SettingsProvider();
    await settings.ready;
    addTearDown(settings.dispose);
    await tester.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider<TransactionProvider>.value(value: provider),
        ChangeNotifierProvider<AccountProvider>(create: (_) => _Accounts()),
        ChangeNotifierProvider<CategoryProvider>(create: (_) => _Categories()),
        ChangeNotifierProvider<DebtProvider>(create: (_) => DebtProvider()),
        ChangeNotifierProvider.value(value: settings),
      ],
      child: MaterialApp(
          home: Scaffold(body: RecentTransactionsWidget(month: month))),
    ));
    await settle(tester);
  }

  test('latest means newest first, from any month, up to the limit', () async {
    for (final (title, date) in [
      ('nov', DateTime(2026, 11, 30, 23)),
      ('oct', DateTime(2026, 10, 1)),
      ('jan', DateTime(2027, 1, 1)),
      ('sep', DateTime(2026, 9, 1)),
    ]) {
      await add(title, date);
    }
    final rows = await helper.getLatestTransactions(
        before: DateTime(2027, 1, 1), limit: 2);
    expect(rows.map((t) => t.title), ['nov', 'oct']);
  });

  testWidgets('a new month still shows last month, and follows changes',
      (tester) async {
    await tester.runAsync(
        () => add('Old lunch', DateTime(now.year, now.month - 1, 15)));
    await show(tester, now);
    expect(find.text('Old lunch'), findsOneWidget);

    await tester.runAsync(() async {
      await add('Fresh lunch', now);
      await add('Planned', DateTime(now.year, now.month, now.day + 2));
    });
    provider.changed();
    await settle(tester);
    expect(find.text('Fresh lunch'), findsOneWidget);
    expect(find.text('Today'), findsOneWidget);
    expect(find.text('Planned'), findsNothing, reason: 'not yet spent');
  });

  testWidgets('an expense whose category is gone stays an expense',
      (tester) async {
    await tester.runAsync(
        () => add('', DateTime(now.year, now.month, now.day - 1)));
    await show(tester, now);
    expect(find.text('Unknown Category'), findsOneWidget);
    expect(find.text('Salary'), findsNothing);
    expect(find.text('-€40.00'), findsOneWidget,
        reason: 'money out, in the account\'s own currency');
    expect(find.text('Euro card'), findsOneWidget);
    expect(find.text('Yesterday'), findsOneWidget);
  });

  testWidgets('See All opens the month being viewed', (tester) async {
    await tester.runAsync(() => add('Then', DateTime(2020, 2, 3)));
    await show(tester, DateTime(2020, 2, 10));
    expect(find.text('Feb 3, 2020'), findsOneWidget);
    await tester.tap(find.text('See All'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    final list = tester
        .widget<AllTransactionsScreen>(find.byType(AllTransactionsScreen));
    expect(list.initialStartDate, DateTime(2020, 2, 1));
    expect(list.initialEndDate, DateTime(2020, 2, 29));
  });

  testWidgets('no transactions at all says so', (tester) async {
    await show(tester, now);
    expect(find.text('No transactions yet'), findsOneWidget);
  });
}
