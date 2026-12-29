import 'dart:math' as math;

import 'package:coin_manager/db/account_db_helper.dart';
import 'package:coin_manager/db/transaction_db_helper.dart';
import 'package:coin_manager/models/account.dart';
import 'package:coin_manager/models/category.dart';
import 'package:coin_manager/models/category_amount.dart';
import 'package:coin_manager/models/transaction.dart';
import 'package:coin_manager/providers/account_provider.dart';
import 'package:coin_manager/providers/category_provider.dart';
import 'package:coin_manager/providers/debt_provider.dart';
import 'package:coin_manager/providers/settings_provider.dart';
import 'package:coin_manager/providers/transaction_provider.dart';
import 'package:coin_manager/screens/all_transactions_screen.dart';
import 'package:coin_manager/utilities/constants.dart';
import 'package:coin_manager/widgets/charts/accounts_pie_chart.dart';
import 'package:coin_manager/widgets/charts/categories_pie_chart.dart';
import 'package:coin_manager/widgets/transaction_item.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart' hide Transaction;

CategoryAmount _slice(int id, double amount, [Color? color]) => CategoryAmount(
      id: id,
      name: 'Category $id',
      icon: 'assets/categories/other.png',
      color: color ?? Color(0xFF000000 + id),
      amount: amount,
    );

Transaction _expense(String id, double amount, DateTime date,
        {int account = 1, int category = 1, bool isExpense = true}) =>
    Transaction(
      id: id,
      amount: amount,
      categoryId: category,
      accountId: account,
      title: id,
      date: date,
      isExpense: isExpense,
      createdOn: date,
      modifiedOn: date,
    );

class _Accounts extends AccountProvider {
  _Accounts(this.rows);
  List<Account> rows;
  @override
  List<Account> get accounts => rows;
  @override
  Future<void> loadAccounts() async {}
}

class _Categories extends CategoryProvider {
  @override
  Map<int, Category> get categoryMap => {
        1: Category(
            id: 1,
            name: 'Food',
            icon: 'assets/categories/tea.png',
            isExpense: true),
      };
  @override
  Future<void> fetchAllCategories() async {}
}

class _Transactions extends TransactionProvider {
  _Transactions(this.rows);
  final List<Transaction> rows;
  @override
  List<Transaction> get transactions => rows;
  @override
  Future<void> loadTransactionsFromDB(
      {bool? isExpense, DateTime? startDate, DateTime? endDate,
      DateTime? totalsStartDate,
      DateTime? totalsEndDate}) async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  test('a donut always adds up to the total', () {
    // One dominant category; the other nine are 1% each.
    final ten = [
      _slice(1, 910),
      for (var i = 2; i <= 10; i++) _slice(i, 10)
    ];
    final slices = donutSlices(ten);
    expect(slices, hasLength(6));
    expect(slices.last.id, otherSliceId);
    expect(slices.last.name, '5 others');
    expect(slices.fold(0.0, (s, c) => s + c.amount),
        ten.fold(0.0, (s, c) => s + c.amount));
    expect(donutSlices(ten.take(6).toList()).last.id, 6,
        reason: 'a group of one is just that category');
    expect(donutSlices(ten.skip(1).toList()), hasLength(9),
        reason: 'without the big one, each is wide enough to stand alone');
    expect(donutSlices([]), isEmpty);
  });

  test('two accounts with the same colour get different slices', () {
    // The spare blue is a near twin of the third account's, so it's skipped.
    const red = Color(0xFFF44336), blue = Color(0xFF2196F3);
    final result = withDistinctColors(
        [_slice(1, 3, red), _slice(2, 2, red), _slice(3, 1, blue)],
        const [Color(0xFF3498DB), Color(0xFF1ABC9C)]);
    expect(result.first.color, red, reason: 'the first keeps its own');
    expect(result[1].color, const Color(0xFF1ABC9C));
    expect(result[2].color, blue);
  });

  test('slice labels are readable, and match the list', () {
    double contrast(Color a, Color b) {
      final l = [a.computeLuminance(), b.computeLuminance()]..sort();
      return (l[1] + 0.05) / (l[0] + 0.05);
    }

    for (final slice in [...AppColors.categoryPalette, const Color(0xFF9E9E9E)]) {
      final label = Color.alphaBlend(onSliceColor(slice), slice);
      expect(contrast(label, slice), greaterThanOrEqualTo(4.3),
          reason: '$slice');
    }

    // The test font draws every letter as a square, so 'Rent' is 48 wide.
    String title(String name, double percent, {double middle = 0}) =>
        sliceTitle(name, percent,
            middle: middle,
            inner: 60,
            outer: 120,
            style: const TextStyle(fontSize: 12));
    expect(shareLabel(58.7), '59%');
    expect(shareLabel(0.4), '<1%');
    expect(title('Rent', 58.7), 'Rent\n59%');
    expect(title('My Bank', 58.7), 'My\nBank\n59%');
    expect(title('Checking', 58.7), '59%', reason: 'wider than the ring');
    expect(title('Rent', 9), '9%');
    expect(title('Rent', 4), '', reason: 'too thin for a label');
  });

  test('net worth trend ends at the shown net worth, not next month', () async {
    await TransactionDBHelper.resetForTests();
    final db = await TransactionDBHelper().openInMemoryDatabaseForTests();
    addTearDown(TransactionDBHelper.resetForTests);
    final now = DateTime.now();
    final account = Account(
      name: 'Bank',
      icon: 'payment',
      color: '#2196F3',
      initialBalance: 100,
      currentBalance: 100,
      createdOn: now,
      modifiedOn: now,
    );
    await db.delete('accounts');
    final id = await AccountDBHelper().insertAccount(account);
    final tx = TransactionDBHelper();
    final firstOfThisMonth = DateTime(now.year, now.month, 1);
    await tx
        .insertTransaction(_expense('rent', 40, firstOfThisMonth, account: id));
    await tx.insertTransaction(_expense(
        'next salary', 5000, DateTime(now.year, now.month + 1, 15),
        account: id, isExpense: false));

    final provider = AccountProvider();
    await provider.loadAccounts();
    final trend = await provider.netWorthTrend(months: 2);
    expect(provider.netWorth, 60);
    expect(trend.last.netWorth, 60);
    expect(trend.first.netWorth, 100,
        reason: 'the 1st belongs to this month, not the last one');
  });

  group('on screen', () {
    Future<void> pump(WidgetTester tester, Widget chart,
        {AccountProvider? accounts, List<Transaction> rows = const []}) async {
      tester.view.physicalSize = const Size(420, 2600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      SharedPreferences.setMockInitialValues({});
      final settings = SettingsProvider();
      await settings.ready;
      addTearDown(settings.dispose);
      await tester.pumpWidget(MultiProvider(
        providers: [
          ChangeNotifierProvider<AccountProvider>.value(
              value: accounts ?? _Accounts([])),
          ChangeNotifierProvider<TransactionProvider>(
              create: (_) => _Transactions(rows)),
          ChangeNotifierProvider<CategoryProvider>(
              create: (_) => _Categories()),
          ChangeNotifierProvider<DebtProvider>(create: (_) => DebtProvider()),
          ChangeNotifierProvider.value(value: settings),
        ],
        child: MaterialApp(
            home: Scaffold(body: SingleChildScrollView(child: chart))),
      ));
      // The donut sweeps in after a short pause.
      await tester.pump(const Duration(milliseconds: 250));
      await tester.pumpAndSettle();
    }

    double drawn(WidgetTester tester) => tester
        .widget<PieChart>(find.byType(PieChart))
        .data
        .sections
        .fold(0.0, (sum, s) => sum + s.value);

    /// Taps the middle of a drawn slice, as a finger would.
    Future<void> tapSlice(WidgetTester tester, int index) async {
      final data = tester.widget<PieChart>(find.byType(PieChart)).data;
      final values = [for (final s in data.sections) s.value];
      final before = values.take(index).fold(0.0, (a, b) => a + b);
      final total = values.fold(0.0, (a, b) => a + b);
      final angle = (data.startDegreeOffset +
              360 * (before + values[index] / 2) / total) *
          math.pi /
          180;
      final radius =
          data.centerSpaceRadius + data.sections[index].radius / 2;
      await tester.tapAt(tester.getCenter(find.byType(PieChart)) +
          Offset(math.cos(angle), math.sin(angle)) * radius);
      await tester.pumpAndSettle();
    }

    List<String> listed(WidgetTester tester) => [
          for (final item
              in tester.widgetList<TransactionItem>(find.byType(TransactionItem)))
            item.transaction.title
        ]..sort();

    // Seven categories, the last two too thin to draw: "2 others".
    const amounts = [500.0, 400.0, 300.0, 200.0, 100.0, 20.0, 10.0];
    final day = DateTime(2026, 12, 5);
    final seven = CategoriesPieChart(
      screenHeight: 800,
      currentMonth: DateTime(2026, 12),
      categories: [for (var i = 1; i <= 7; i++) _slice(i, amounts[i - 1])],
    );
    final sevenRows = [
      for (var i = 1; i <= 7; i++)
        _expense('c$i', amounts[i - 1], day, category: i)
    ];

    testWidgets('"others" is named on the pie and opens what it groups',
        (tester) async {
      await pump(tester, seven, rows: sevenRows);
      await tapSlice(tester, 5);
      expect(listed(tester), ['c6', 'c7']);
      await tester.pageBack();
      await tester.pumpAndSettle();
      // The label is the obvious thing to tap, so it opens them too.
      await tester.tap(find.text('2 others'));
      await tester.pumpAndSettle();
      expect(listed(tester), ['c6', 'c7']);
    });

    testWidgets('each category shows its change from the month before',
        (tester) async {
      CategoriesPieChart chart(Map<int, double> previous) => CategoriesPieChart(
            screenHeight: 800,
            // January, so the month before is in another year.
            currentMonth: DateTime(2026, 1),
            previousAmounts: previous,
            categories: [
              _slice(1, 160),
              _slice(2, 70),
              _slice(3, 50),
              _slice(4, 20),
            ],
          );
      Finder row(String text, IconData arrow) => find.ancestor(
          of: find.textContaining(text),
          matching: find.ancestor(
              of: find.byIcon(arrow), matching: find.byType(Row)));

      await pump(tester, chart({1: 100, 2: 100, 3: 50.2}));
      expect(row('60 vs Dec', Icons.arrow_upward), findsWidgets);
      expect(row('30 vs Dec', Icons.arrow_downward), findsWidgets);
      expect(find.text('Same as Dec'), findsOneWidget);
      expect(find.text('None in Dec'), findsOneWidget);
      expect(find.textContaining('so far'), findsNothing,
          reason: 'a finished month needs no caveat');

      await pump(tester, chart({}));
      expect(find.textContaining('Dec'), findsNothing,
          reason: 'nothing to compare with');
    });

    testWidgets('a row opens its transactions, under its own name',
        (tester) async {
      await pump(tester, seven, rows: sevenRows);
      await tester.tap(find.text('Category 1'));
      await tester.pumpAndSettle();
      expect(listed(tester), ['c1']);
      expect(
          find.descendant(of: find.byType(AppBar), matching: find.text('Food')),
          findsOneWidget);
    });

    testWidgets('View Details leaves hidden categories out', (tester) async {
      await pump(tester, seven, rows: sevenRows);
      await tester.tap(find.byType(Checkbox).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('View Details'));
      await tester.pumpAndSettle();
      expect(listed(tester), ['c2', 'c3', 'c4', 'c5', 'c6', 'c7']);
    });

    testWidgets('View Details with nothing hidden is unfiltered',
        (tester) async {
      await pump(tester, seven, rows: sevenRows);
      await tester.tap(find.text('View Details'));
      await tester.pumpAndSettle();
      expect(listed(tester), hasLength(7));
      final screen = tester
          .widget<AllTransactionsScreen>(find.byType(AllTransactionsScreen));
      expect(screen.initialCategoryIds, isNull);
    });

    testWidgets('an account slice opens that account, deleted ones included',
        (tester) async {
      final bank = Account(
        id: 1,
        name: 'Bank',
        icon: 'payment',
        color: '#F44336',
        initialBalance: 0,
        currentBalance: 0,
        createdOn: day,
        modifiedOn: day,
      );
      // Accounts 8 and 9 no longer exist: drawn as one "Unknown Account".
      final rows = [
        _expense('bank', 30, day),
        _expense('old8', 10, day, account: 8),
        _expense('old9', 5, day, account: 9),
      ];
      final chart = AccountsPieChart(currentMonth: DateTime(2026, 12));
      await pump(tester, chart, accounts: _Accounts([bank]), rows: rows);
      await tapSlice(tester, 0);
      expect(listed(tester), ['bank']);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tapSlice(tester, 1);
      expect(listed(tester), ['old8', 'old9']);
    });

    testWidgets('shares are of all spending, and hiding one updates them',
        (tester) async {
      // Eight categories: 650 + 7 x 50 = 1000, so the first is exactly 65%.
      await pump(
          tester,
          CategoriesPieChart(
            screenHeight: 800,
            currentMonth: DateTime(2026, 12),
            categories: [
              _slice(1, 650),
              for (var i = 2; i <= 8; i++) _slice(i, 50),
            ],
          ));
      expect(find.text('65%'), findsOneWidget);
      expect(find.text('5%'), findsNWidgets(7));
      expect(drawn(tester), closeTo(1000, 0.01));

      await tester.tap(find.byType(Checkbox).first);
      await tester.pumpAndSettle();
      expect(find.text('Hidden'), findsOneWidget);
      expect(drawn(tester), closeTo(350, 0.01));
    });

    testWidgets('a month without spending says so', (tester) async {
      await pump(
          tester,
          CategoriesPieChart(
              screenHeight: 800,
              currentMonth: DateTime(2026, 12),
              categories: const []));
      expect(find.text('No spending this month'), findsOneWidget);
    });

    testWidgets('an account that appears later is included', (tester) async {
      final now = DateTime.now();
      Account account(int id, String name) => Account(
            id: id,
            name: name,
            icon: 'payment',
            color: '#F44336',
            initialBalance: 0,
            currentBalance: 0,
            createdOn: now,
            modifiedOn: now,
          );
      final accounts = _Accounts([account(1, 'Bank')]);
      await pump(tester, AccountsPieChart(currentMonth: now),
          accounts: accounts,
          rows: [_expense('a', 30, now), _expense('b', 10, now, account: 2)]);
      accounts.rows = [account(1, 'Bank'), account(2, 'Card')];
      accounts.notifyListeners();
      await tester.pumpAndSettle();
      expect(find.text('Card'), findsOneWidget);
      expect(find.text('Hidden'), findsNothing);
      expect(drawn(tester), closeTo(40, 0.01));
    });
  });
}
