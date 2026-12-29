import 'package:coin_manager/db/monthly_budget_db_helper.dart';
import 'package:coin_manager/db/transaction_db_helper.dart';
import 'package:coin_manager/models/budget_scope.dart';
import 'package:coin_manager/models/category.dart';
import 'package:coin_manager/models/transaction.dart';
import 'package:coin_manager/providers/account_provider.dart';
import 'package:coin_manager/providers/category_provider.dart';
import 'package:coin_manager/providers/monthly_budget_provider.dart';
import 'package:coin_manager/providers/settings_provider.dart';
import 'package:coin_manager/providers/transaction_provider.dart';
import 'package:coin_manager/screens/manage_budget.dart';
import 'package:coin_manager/utilities/budget_projection.dart';
import 'package:coin_manager/widgets/budget_progress_card.dart';
import 'package:coin_manager/widgets/quick_stats_widget.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart' hide Transaction;

Category _category(int id, String name) => Category(
    id: id, name: name, icon: 'assets/categories/tea.png', isExpense: true);

class _Categories extends CategoryProvider {
  @override
  List<Category> get categories => [_category(1, 'Food'), _category(2, 'Fun')];
  @override
  Future<void> fetchAllCategories() async {}
}

/// Budget storage held in memory: widget tests can't wait on real SQLite.
class _Budgets extends MonthlyBudgetProvider {
  double total = 3200;
  Map<String, double> split = {'Food': 2000, 'Fun': 1200};
  final saves = <double>[];
  @override
  Future<void> loadMonthlyData(String month) async {}
  @override
  Future<void> reload() async {}
  @override
  double getTotalBudget(String month) => total;
  @override
  double getBudget(String categoryName, String month) =>
      split[categoryName] ?? 0;
  @override
  Future<bool> hasBudgetFor(String month) async => true;
  @override
  Future<void> saveMonthBudget({
    required String month,
    required double totalBudget,
    required Map<String, double> categoryBudgets,
    BudgetScope scope = BudgetScope.allExpenses,
  }) async {
    saves.add(totalBudget);
    split = categoryBudgets;
  }
}

class _Transactions extends TransactionProvider {
  _Transactions(this.rows);
  final List<Transaction> rows;
  @override
  List<Transaction> get transactions => rows;
  @override
  bool get isTransactionsLoaded => true;
  @override
  Future<void> loadTransactionsFromDB({
    bool? isExpense,
    DateTime? startDate,
    DateTime? endDate,
    DateTime? totalsStartDate,
    DateTime? totalsEndDate,
  }) async {}
  @override
  Future<List<Transaction>> getExpensesForRange({
    required DateTime startDate,
    required DateTime endDate,
  }) async =>
      rows
          .where(
              (t) => !t.date.isBefore(startDate) && !t.date.isAfter(endDate))
          .toList();
}

Transaction _expense(double amount, DateTime date, {int account = 1}) =>
    Transaction(
      id: '$amount-$date',
      amount: amount,
      categoryId: 1,
      accountId: account,
      title: 'Test',
      date: date,
      isExpense: true,
      createdOn: date,
      modifiedOn: date,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  group('stored budgets', () {
    final db = MonthlyBudgetDBHelper();
    setUp(() async {
      await MonthlyBudgetDBHelper.resetForTests();
      await db.openInMemoryDatabaseForTests();
      for (final month in ['2026-11', '2026-12']) {
        await db.saveMonthBudget(
          month: month,
          totalAmount: 1000,
          categoryBudgets: {'Food': 600, 'Fun': 400},
          scope: BudgetScope.allExpenses,
        );
      }
    });
    tearDown(MonthlyBudgetDBHelper.resetForTests);

    test('renaming a category keeps its budget in every month', () async {
      await db.renameCategory('Food', 'Eating out');
      for (final month in ['2026-11', '2026-12']) {
        expect(await db.getAllBudgetsForMonth(month),
            {'Eating out': 600, 'Fun': 400});
      }
    });

    test('renaming onto a name that has a budget keeps one figure', () async {
      await db.renameCategory('Food', 'Fun');
      expect(await db.getAllBudgetsForMonth('2026-12'), {'Fun': 400});
    });

    test('deleting a category removes its budget from every month', () async {
      await db.deleteCategory('Food');
      for (final month in ['2026-11', '2026-12']) {
        expect(await db.getAllBudgetsForMonth(month), {'Fun': 400});
      }
    });

    test('a cleared month stays cleared instead of being refilled', () async {
      final provider = MonthlyBudgetProvider();
      expect(await provider.isMonthDecided('2027-01'), isFalse);
      await provider.clearMonth('2026-12');
      expect(await provider.isMonthDecided('2026-12'), isTrue);
      expect(await provider.rollOverBudget('2026-12'), isNull);
      expect(await db.getTotalBudget('2026-12'), 0);
      expect(await provider.rollOverBudget('2027-01'), '2026-11');
    });
  });

  test('month history leaves out future and excluded spending', () async {
    await TransactionDBHelper.resetForTests();
    final db = TransactionDBHelper();
    await db.openInMemoryDatabaseForTests();
    addTearDown(TransactionDBHelper.resetForTests);
    final now = DateTime.now();
    await db.insertTransaction(_expense(10, now));
    await db.insertTransaction(_expense(99, now.add(const Duration(days: 2))));

    final rows = await TransactionProvider().getExpensesForRange(
      startDate: now.subtract(const Duration(days: 1)),
      endDate: now.add(const Duration(days: 5)),
    );
    expect(rows.map((t) => t.amount), [10]);
  });

  test('month-end estimate converts foreign accounts', () {
    final result = BudgetProjection.compute(
      monthExpensesToDate: [_expense(1000, DateTime(2026, 12, 5), account: 2)],
      upcomingRecurring: const [],
      selectedMonth: DateTime(2026, 11),
      totalBudget: 500,
      amountOf: (t) => t.amount / 100,
      now: DateTime(2026, 12, 27),
    );
    expect(result.projected, 10);
  });

  group('on screen', () {
    late SettingsProvider settings;
    late _Budgets budgets;

    Future<void> pump(WidgetTester tester, Widget child,
        {List<Transaction> rows = const []}) async {
      tester.view.physicalSize = const Size(400, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      SharedPreferences.setMockInitialValues({});
      settings = SettingsProvider();
      await settings.ready;
      addTearDown(settings.dispose);
      budgets = _Budgets();
      await tester.pumpWidget(MultiProvider(
        providers: [
          ChangeNotifierProvider<TransactionProvider>(
              create: (_) => _Transactions(rows)),
          ChangeNotifierProvider<CategoryProvider>(
              create: (_) => _Categories()),
          ChangeNotifierProvider<MonthlyBudgetProvider>.value(value: budgets),
          ChangeNotifierProvider<AccountProvider>(
              create: (_) => AccountProvider()),
          ChangeNotifierProvider.value(value: settings),
        ],
        child: MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: Column(children: [
                TextButton(
                  onPressed: () => Navigator.push(
                      context, MaterialPageRoute(builder: (_) => child)),
                  child: const Text('open'),
                ),
              ]),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
    }

    double sumOfCategoryFields(WidgetTester tester) => tester
        .widgetList<TextFormField>(find.byType(TextFormField))
        .skip(1)
        .fold(0, (sum, f) => sum + (double.tryParse(f.controller!.text) ?? 0));

    testWidgets('Auto Fill splits the total just typed', (tester) async {
      await pump(tester, const ManageBudgetScreen());
      await tester.enterText(find.byType(TextFormField).first, '1000');
      await tester.pump();
      await tester.tap(find.text('Auto Fill'));
      await tester.pumpAndSettle();
      expect(
          tester
              .widget<TextFormField>(find.byType(TextFormField).first)
              .controller!
              .text,
          '1000');
      expect(sumOfCategoryFields(tester), closeTo(1000, 0.01));
    });

    testWidgets('Auto Fill covers what was spent last month', (tester) async {
      final now = DateTime.now();
      await pump(tester, const ManageBudgetScreen(),
          rows: [_expense(900, DateTime(now.year, now.month - 1, 3))]);
      await tester.enterText(find.byType(TextFormField).first, '1000');
      await tester.pump();
      await tester.tap(find.text('Auto Fill'));
      await tester.pumpAndSettle();
      final food =
          tester.widget<TextFormField>(find.byType(TextFormField).at(1));
      expect(double.parse(food.controller!.text), greaterThan(900));
      expect(sumOfCategoryFields(tester), closeTo(1000, 0.01));
    });

    testWidgets('an amount the app cannot read is not accepted',
        (tester) async {
      await pump(tester, const ManageBudgetScreen());
      final food = find.byType(TextFormField).at(1);
      final before = tester.widget<TextFormField>(food).controller!.text;
      await tester.enterText(food, '1,200');
      await tester.enterText(food, '-5');
      expect(tester.widget<TextFormField>(food).controller!.text, before);
    });

    testWidgets('leaving with unsaved amounts asks first', (tester) async {
      await pump(tester, const ManageBudgetScreen());
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(ManageBudgetScreen), findsNothing,
          reason: 'nothing changed, so nothing to ask');

      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField).first, '1000');
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Discard changes?'), findsOneWidget);
      await tester.tap(find.text('Keep editing'));
      await tester.pumpAndSettle();
      expect(find.byType(ManageBudgetScreen), findsOneWidget);
      expect(budgets.saves, isEmpty);
    });

    Widget card(DateTime month) => Scaffold(
        body: ListView(children: [QuickStatsWidget(selectedMonth: month)]));

    testWidgets('a finished month says how it ended', (tester) async {
      final now = DateTime.now();
      final last = DateTime(now.year, now.month - 1, 10);
      await pump(tester, card(last), rows: [_expense(3000, last)]);
      expect(find.text('Under budget'), findsOneWidget);
      expect(find.text('Left per day'), findsNothing);
      expect(find.text('Total spent'), findsOneWidget);
    });

    testWidgets('a month that has not started makes no claims', (tester) async {
      final now = DateTime.now();
      await pump(tester, card(DateTime(now.year, now.month + 1, 1)));
      expect(find.text('Not started'), findsOneWidget);
      expect(find.text('On track'), findsNothing);
    });

    testWidgets('a category says what is left or over', (tester) async {
      Widget row(double spent) => BudgetProgressCard(
            categoryName: 'Food',
            categoryIcon: 'assets/categories/tea.png',
            categoryColor: Colors.green,
            daysRemaining: 5,
            daysElapsed: 26,
            periodDays: 31,
            spentAmount: spent,
            budgetAmount: 500,
            currencySymbol: '\$',
          );
      await pump(
          tester, Scaffold(body: Column(children: [row(380), row(560)])));
      expect(find.text('\$120 left'), findsOneWidget);
      expect(find.text('\$60 over'), findsOneWidget);
    });
  });
}
