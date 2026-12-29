import 'package:coin_manager/db/transaction_db_helper.dart';
import 'package:coin_manager/models/transaction.dart';
import 'package:coin_manager/providers/account_provider.dart';
import 'package:coin_manager/providers/category_provider.dart';
import 'package:coin_manager/providers/debt_provider.dart';
import 'package:coin_manager/providers/settings_provider.dart';
import 'package:coin_manager/providers/transaction_provider.dart';
import 'package:coin_manager/screens/balance_card.dart';
import 'package:coin_manager/screens/calendar_expense_screen.dart';
import 'package:coin_manager/screens/home_scrn.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart' hide Transaction;

class _Transactions extends TransactionProvider {
  final loads = <DateTime?>[];
  @override
  bool get isTransactionsLoaded => true;
  @override
  Future<void> loadTransactionsFromDB({
    bool? isExpense,
    DateTime? startDate,
    DateTime? endDate,
    DateTime? totalsStartDate,
    DateTime? totalsEndDate,
  }) async =>
      loads.add(startDate);
  @override
  Future<void> loadUpcomingTransactions({bool notify = true}) async {}
  @override
  Future<void> loadPreviousMonthExpenses(DateTime currentMonth,
      {bool notify = true}) async {}
}

class _Accounts extends AccountProvider {
  @override
  Future<void> loadAccounts() async {}
  @override
  Future<void> loadRates(String baseCurrency) async {}
}

class _Categories extends CategoryProvider {
  @override
  Future<void> fetchAllCategories() async {}
}

class _Debts extends DebtProvider {
  @override
  Future<void> loadDebtsFromDB() async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  late _Transactions transactions;
  late SettingsProvider settings;
  Widget app(Widget child) => MultiProvider(
        providers: [
          ChangeNotifierProvider<TransactionProvider>.value(
              value: transactions),
          ChangeNotifierProvider<AccountProvider>(create: (_) => _Accounts()),
          ChangeNotifierProvider<CategoryProvider>(
              create: (_) => _Categories()),
          ChangeNotifierProvider<DebtProvider>(create: (_) => _Debts()),
          ChangeNotifierProvider.value(value: settings),
        ],
        child: MaterialApp(home: Scaffold(body: child)),
      );

  setUp(() async {
    transactions = _Transactions();
    SharedPreferences.setMockInitialValues({
      for (final key in [
        'QuickStats',
        'UpcomingPayments',
        'DebtSummary',
        'Goals',
        'BudgetChart',
        'RecentTransactions',
      ])
        'showHome$key': false,
    });
    settings = SettingsProvider();
    await settings.ready;
  });

  testWidgets('Home takes its month back when it reappears', (tester) async {
    final visible = ValueNotifier(true);
    await tester.pumpWidget(app(ValueListenableBuilder(
      valueListenable: visible,
      builder: (_, on, child) => TickerMode(enabled: on, child: child!),
      child: const HomePage(),
    )));
    await tester.pump(const Duration(seconds: 1));
    final now = DateTime.now();
    final month = DateTime(now.year, now.month);
    expect(transactions.loads, [month]);

    visible.value = false;
    await tester.pump();
    expect(transactions.loads, [month]);

    visible.value = true;
    await tester.pump(const Duration(seconds: 1));
    expect(transactions.loads, [month, month]);
  });

  testWidgets('the calendar opens on old months', (tester) async {
    await tester.pumpWidget(
        app(CalendarExpenseScreen(selectedMonth: DateTime(2015, 8))));
    await tester.pump(const Duration(seconds: 1));
    expect(tester.takeException(), isNull);
    expect(find.text('August 2015'), findsOneWidget);
  });

  testWidgets('the comparison names its month and says more or less',
      (tester) async {
    Widget card(DateTime month) => app(BalanceCard(
          screenWidth: 390,
          totalIncome: 0,
          totalExpenses: 150,
          previousMonthExpenses: 100,
          selectedMonth: month,
          onMonthChanged: (_) {},
        ));
    await tester.pumpWidget(card(DateTime(2020, 1)));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('vs December'), findsOneWidget);
    expect(find.textContaining('50.00 more spent'), findsOneWidget);

    final now = DateTime.now();
    await tester.pumpWidget(card(now));
    await tester.pump(const Duration(seconds: 1));
    final last = DateFormat('MMMM').format(DateTime(now.year, now.month - 1));
    // Same days, not the whole month.
    expect(find.textContaining('vs $last 1'), findsOneWidget);
  });

  test('last month\'s total follows later edits', () async {
    await TransactionDBHelper.resetForTests();
    addTearDown(TransactionDBHelper.resetForTests);
    final helper = TransactionDBHelper();
    final db = await helper.openInMemoryDatabaseForTests();
    await db.delete('transactions');
    final provider = TransactionProvider();
    for (final (id, total) in [('a', 10.0), ('b', 20.0)]) {
      await helper.insertTransaction(Transaction.createNew(
          id: id,
          title: id,
          amount: 10,
          categoryId: 1,
          accountId: 1,
          date: DateTime(2020, 11, 5),
          isExpense: true));
      await provider.loadPreviousMonthExpenses(DateTime(2020, 12));
      expect(provider.previousMonthExpenses, total);
    }
  });
}
