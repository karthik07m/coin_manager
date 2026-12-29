import 'dart:math';

import 'package:coin_manager/db/transaction_db_helper.dart';
import 'package:coin_manager/models/transaction.dart';
import 'package:coin_manager/providers/account_provider.dart';
import 'package:coin_manager/providers/category_provider.dart';
import 'package:coin_manager/providers/debt_provider.dart';
import 'package:coin_manager/providers/settings_provider.dart';
import 'package:coin_manager/providers/transaction_provider.dart';
import 'package:coin_manager/screens/all_transactions_screen.dart';
import 'package:coin_manager/screens/balance_card.dart';
import 'package:coin_manager/screens/calendar_expense_screen.dart';
import 'package:coin_manager/screens/transaction_form.dart';
import 'package:coin_manager/widgets/transaction_item.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart' hide Transaction;

/// Loads are done up front in [tester.runAsync]; screens only read.
class _Transactions extends TransactionProvider {
  bool frozen = false;
  @override
  Future<void> loadTransactionsFromDB({
    bool? isExpense,
    DateTime? startDate,
    DateTime? endDate,
    DateTime? totalsStartDate,
    DateTime? totalsEndDate,
  }) async {
    if (frozen) return;
    await super.loadTransactionsFromDB(
        isExpense: isExpense, startDate: startDate, endDate: endDate);
  }

  @override
  Future<void> loadScheduledTransactions(DateTime month) async {
    if (!frozen) await super.loadScheduledTransactions(month);
  }

  @override
  Future<int?> getLastCategoryId(bool isExpense) async => null;
}

class _Accounts extends AccountProvider {
  @override
  Future<void> loadAccounts() async {}
}

class _Categories extends CategoryProvider {
  @override
  Future<void> fetchAllCategories() async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  final now = DateTime.now();
  final helper = TransactionDBHelper();
  late _Transactions provider;
  late SettingsProvider settings;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    settings = SettingsProvider();
    await settings.ready;
    await TransactionDBHelper.resetForTests();
    final db = await helper.openInMemoryDatabaseForTests();
    await db.delete('transactions');
    provider = _Transactions();
  });
  tearDown(TransactionDBHelper.resetForTests);

  Future<void> add(String title, DateTime date, double amount,
          {bool isExpense = true}) =>
      helper.insertTransaction(Transaction.createNew(
          id: title,
          title: title,
          amount: amount,
          categoryId: 99, // deleted
          accountId: 1,
          date: date,
          isExpense: isExpense));

  Widget app(Widget child) => MultiProvider(
        providers: [
          ChangeNotifierProvider<TransactionProvider>.value(value: provider),
          ChangeNotifierProvider<AccountProvider>(create: (_) => _Accounts()),
          ChangeNotifierProvider<CategoryProvider>(
              create: (_) => _Categories()),
          ChangeNotifierProvider(create: (_) => DebtProvider()),
          ChangeNotifierProvider.value(value: settings),
        ],
        child: MaterialApp(home: Scaffold(body: child)),
      );

  Widget card(DateTime month,
          {double income = 0, double expenses = 0, double previous = 100}) =>
      app(SingleChildScrollView(
        child: BalanceCard(
          screenWidth: 390,
          totalIncome: income,
          totalExpenses: expenses,
          previousMonthExpenses: previous,
          selectedMonth: month,
          onMonthChanged: (_) {},
        ),
      ));

  Future<void> openCalendar(WidgetTester tester, DateTime month) async {
    tester.view.physicalSize = const Size(400, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.runAsync(() async {
      await provider.loadTransactionsFromDB(
          startDate: month, endDate: DateTime(month.year, month.month + 1, 0));
      await provider.loadScheduledTransactions(month);
    });
    provider.frozen = true;
    await tester.pumpWidget(app(CalendarExpenseScreen(selectedMonth: month)));
    await tester.pump(const Duration(seconds: 1));
  }

  test('this month is compared with the same days of last month', () async {
    final lastDay = DateTime(now.year, now.month, 0).day;
    for (var day = 1; day <= lastDay; day++) {
      await add('d$day', DateTime(now.year, now.month - 1, day, 20), 1);
    }
    await provider.loadPreviousMonthExpenses(now);
    expect(provider.previousMonthExpenses, min(now.day, lastDay));
  });

  test('scheduled entries are listed once and stay out of the totals',
      () async {
    final next = DateTime(now.year, now.month + 1);
    await add('rent', DateTime(next.year, next.month, 7), 2000);
    await provider.loadTransactionsFromDB(
        startDate: next, endDate: DateTime(next.year, next.month + 1, 0));
    await provider.loadScheduledTransactions(next);
    expect(provider.transactions, isEmpty);
    expect(provider.transactionsWithScheduled.map((t) => t.id), ['rent']);

    // A past month has none, and drops the ones from before.
    await provider.loadScheduledTransactions(DateTime(2020));
    expect(provider.transactionsWithScheduled, isEmpty);
  });

  testWidgets('the card says what its figure means', (tester) async {
    Future<void> show(Widget w) async {
      await tester.pumpWidget(w);
      await tester.pump(const Duration(seconds: 1));
    }

    await show(card(DateTime(2020, 11), income: 100, expenses: 150));
    expect(find.text('Overspent in November'), findsOneWidget);
    expect(find.textContaining('-'), findsNothing);
    expect(find.textContaining('−'), findsNothing);

    await show(card(now, expenses: 150));
    expect(find.text('Overspent so far'), findsOneWidget);

    // Sums that only miss zero by rounding are not overspending.
    await show(card(now, income: 0.3, expenses: 0.1 + 0.2));
    expect(find.text('Left this month'), findsOneWidget);

    await show(card(DateTime(now.year + 1, 1), income: 500, expenses: 150));
    expect(find.text('Expected left in January'), findsOneWidget);
    expect(find.textContaining('less spent'), findsNothing);
    expect(find.textContaining('vs '), findsNothing);
  });

  testWidgets('Income and Expenses open their own lists', (tester) async {
    provider.frozen = true;
    for (final (label, isExpense) in [('Income', false), ('Expenses', true)]) {
      await tester.pumpWidget(card(now, income: 500, expenses: 150));
      await tester.pump(const Duration(seconds: 1));
      await tester.tap(find.text(label));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(CalendarExpenseScreen), findsNothing);
      expect(
          tester
              .widget<AllTransactionsScreen>(find.byType(AllTransactionsScreen))
              .initialIsExpense,
          isExpense);
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('the summary explains the card and ignores one huge day',
      (tester) async {
    await tester.runAsync(() async {
      await add('pay', DateTime(2020, 11, 1), 3000, isExpense: false);
      await add('coffee', DateTime(2020, 11, 2), 10);
      await add('food', DateTime(2020, 11, 3), 30);
      await add('rent', DateTime(2020, 11, 7), 2000);
    });
    await openCalendar(tester, DateTime(2020, 11));
    expect(find.textContaining('3,000.00'), findsOneWidget);
    expect(find.textContaining('2,040.00'), findsOneWidget);
    expect(find.text('Left'), findsOneWidget);
    expect(find.textContaining('960.00'), findsOneWidget);
    expect(find.text('Biggest day (Nov 7)'), findsOneWidget);
    expect(find.textContaining(RegExp(r'\D30\.00')), findsOneWidget);
  });

  testWidgets('a day opens its entries, an empty one offers to add',
      (tester) async {
    await tester.runAsync(() => add('coffee', DateTime(2020, 11, 2), 10));
    await openCalendar(tester, DateTime(2020, 11));

    await tester.tap(find.text('12'));
    await tester.pumpAndSettle();
    expect(find.text('Nothing recorded on this day'), findsOneWidget);
    await tester.tap(find.text('Add transaction'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(
        DateUtils.isSameDay(
            tester.widget<TransactionForm>(find.byType(TransactionForm)).date,
            DateTime(2020, 11, 12)),
        isTrue);
    expect(find.text('Nov 12, 2020'), findsOneWidget);
    tester.state<NavigatorState>(find.byType(Navigator).first)
      ..pop()
      ..pop();
    await tester.pumpAndSettle();

    await tester.tap(find.text('2').first);
    await tester.pumpAndSettle();
    // Its category was deleted; it used to borrow another one's name.
    expect(find.text('Unknown Category'), findsOneWidget);
    await tester.tap(find.byType(TransactionItem));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(TransactionForm), findsOneWidget);
  });

  testWidgets('a month ahead shows what is scheduled', (tester) async {
    final next = DateTime(now.year, now.month + 1);
    await tester.runAsync(
        () => add('rent', DateTime(next.year, next.month, 7), 2000));
    await openCalendar(tester, next);
    expect(find.text('Scheduled so far'), findsOneWidget);
    expect(find.text('Expected shortfall'), findsOneWidget);
    await tester.tap(find.text('7').first);
    await tester.pumpAndSettle();
    expect(find.text('rent'), findsOneWidget);
  });
}
