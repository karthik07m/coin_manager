import 'package:coin_manager/db/account_db_helper.dart';
import 'package:coin_manager/db/transaction_db_helper.dart';
import 'package:coin_manager/models/account.dart';
import 'package:coin_manager/models/transaction.dart';
import 'package:coin_manager/providers/account_provider.dart';
import 'package:coin_manager/providers/category_provider.dart';
import 'package:coin_manager/providers/debt_provider.dart';
import 'package:coin_manager/providers/settings_provider.dart';
import 'package:coin_manager/providers/transaction_provider.dart';
import 'package:coin_manager/screens/all_transactions_screen.dart';
import 'package:coin_manager/utilities/theme_helper.dart';
import 'package:coin_manager/widgets/tab_gate.dart';
import 'package:coin_manager/widgets/transaction_item.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart' hide Transaction;

Transaction _tx(DateTime date) => Transaction(
      id: 't$date',
      amount: 20,
      categoryId: 1,
      accountId: 1,
      title: 'Lunch',
      date: date,
      isExpense: true,
      createdOn: date,
      modifiedOn: date,
    );

class _Accounts extends AccountProvider {
  @override
  bool get isLoaded => true;
  @override
  Account? getAccountById(int id) => Account(
      id: 1,
      name: 'Main ',
      icon: 'payment',
      color: '#2196F3',
      currency: 'USD',
      createdOn: DateTime(2026),
      modifiedOn: DateTime(2026));
}

class _Categories extends CategoryProvider {
  @override
  Future<void> fetchAllCategories() async {}
}

class _Transactions extends TransactionProvider {
  final loads = <DateTime?>[];
  @override
  List<Transaction> get transactions => [];
  @override
  Future<void> loadTransactionsFromDB(
      {bool? isExpense, DateTime? startDate, DateTime? endDate,
      DateTime? totalsStartDate,
      DateTime? totalsEndDate}) async {
    loads.add(startDate);
  }

  void ping() => notifyListeners();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  final transactions = _Transactions();

  Future<void> show(WidgetTester tester, Widget child) async {
    SharedPreferences.setMockInitialValues(
        {'currencyCode': 'USD', 'enableNotifications': false});
    final settings = SettingsProvider();
    await settings.ready;
    addTearDown(settings.dispose);
    await tester.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider<AccountProvider>(create: (_) => _Accounts()),
        ChangeNotifierProvider<TransactionProvider>.value(value: transactions),
        ChangeNotifierProvider<CategoryProvider>(create: (_) => _Categories()),
        ChangeNotifierProvider(create: (_) => DebtProvider()),
        ChangeNotifierProvider.value(value: settings),
      ],
      child: MaterialApp(home: child),
    ));
    await tester.pumpAndSettle();
  }

  testWidgets('a hidden tab waits, then catches up when shown', (tester) async {
    var builds = 0;
    final body = Builder(builder: (context) {
      context.watch<TransactionProvider>();
      builds++;
      return const SizedBox();
    });
    final active = ValueNotifier(false);
    addTearDown(active.dispose);
    await show(
        tester,
        ValueListenableBuilder(
            valueListenable: active,
            builder: (_, on, __) => TabGate(active: on, child: body)));
    expect(builds, 1);
    transactions.ping();
    await tester.pump();
    transactions.ping();
    await tester.pump();
    expect(builds, 1, reason: 'nothing to draw while hidden');
    active.value = true;
    await tester.pump();
    expect(builds, 2, reason: 'one redraw for both missed updates');
    transactions.ping();
    await tester.pump();
    expect(builds, 3);
    active.value = false;
    await tester.pump();
    active.value = true;
    await tester.pump();
    expect(builds, 3, reason: 'nothing was missed');
  });

  test('a reload never shows an opening balance as the balance', () async {
    await TransactionDBHelper.resetForTests();
    addTearDown(TransactionDBHelper.resetForTests);
    final db = await TransactionDBHelper().openInMemoryDatabaseForTests();
    final accounts = AccountProvider();
    await accounts.loadAccounts();
    final id = accounts.accounts.first.id!;
    await db.insert('transactions',
        (_tx(DateTime(2026, 1, 5))..accountId = id).toMap());
    final opening = accounts.getAccountById(id)!.initialBalance;
    await accounts.loadAccounts();
    expect(accounts.getAccountById(id)!.currentBalance, opening - 20);

    final seen = <double>{};
    var done = false;
    final load = accounts.loadAccounts().then((_) => done = true);
    while (!done) {
      seen.add(accounts.getAccountById(id)!.currentBalance);
      await Future<void>.delayed(Duration.zero);
    }
    await load;
    expect(seen, {opening - 20});
    expect(await AccountDBHelper().calculateAccountBalance(id), opening - 20);
  });

  testWidgets('a search looks through every date unless dates were picked',
      (tester) async {
    final now = DateTime.now();
    final month = DateTime(now.year, now.month);
    transactions.loads.clear();
    await show(tester, const AllTransactionsScreen());
    expect(transactions.loads, [month]);
    await tester.enterText(find.byType(TextField), 'lunch');
    await tester.pumpAndSettle();
    expect(transactions.loads, [month, DateTime(2000)]);
    await tester.enterText(find.byType(TextField), '');
    await tester.pumpAndSettle();
    expect(transactions.loads.last, month);

    await tester.tap(find.text('Today'));
    await tester.enterText(find.byType(TextField), 'lunch');
    await tester.pumpAndSettle();
    expect(transactions.loads.last, DateTime(now.year, now.month, now.day));
    await tester.tap(find.text('Search all dates'));
    await tester.pumpAndSettle();
    expect(transactions.loads.last, DateTime(2000));
    expect(find.text('Search all dates'), findsNothing);
  });

  testWidgets('a row names its account, and a time only if one was recorded',
      (tester) async {
    await show(
        tester,
        Column(children: [
          TransactionItem(_tx(DateTime(2026, 5, 4)), null),
          TransactionItem(_tx(DateTime(2026, 5, 4, 9, 30)), null,
              showAccount: false),
        ]));
    expect(find.textContaining('12:00'), findsNothing);
    expect(find.textContaining('9:30'), findsOneWidget);
    expect(find.text('Unknown Category · Main'), findsOneWidget);
    expect(find.text('Unknown Category'), findsOneWidget);
  });

  test('accent text is readable whatever accent is chosen', () {
    double contrast(Color a, Color b) {
      final x = a.computeLuminance(), y = b.computeLuminance();
      return ((x > y ? x : y) + 0.05) / ((x > y ? y : x) + 0.05);
    }

    for (final accent in [Colors.yellow, Colors.pink, const Color(0xFF2ECC71)]) {
      for (final (background, toward) in [
        (const Color(0xFFDFEEDF), Colors.black),
        (const Color(0xFF17191A), Colors.white),
      ]) {
        expect(contrast(readableAccent(accent, background, toward), background),
            greaterThanOrEqualTo(4.5));
      }
    }
    const dark = Color(0xFF1B5E20);
    expect(readableAccent(dark, Colors.white, Colors.black), dark,
        reason: 'left alone when already readable');
  });
}
