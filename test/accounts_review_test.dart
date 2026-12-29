import 'dart:io';

import 'package:coin_manager/db/debt_db_helper.dart';
import 'package:coin_manager/models/account.dart';
import 'package:coin_manager/models/debt.dart';
import 'package:coin_manager/models/debt_payment.dart';
import 'package:coin_manager/models/transaction.dart';
import 'package:coin_manager/providers/account_provider.dart';
import 'package:coin_manager/providers/category_provider.dart';
import 'package:coin_manager/providers/debt_provider.dart';
import 'package:coin_manager/providers/settings_provider.dart';
import 'package:coin_manager/providers/transaction_provider.dart';
import 'package:coin_manager/screens/account_form_screen.dart';
import 'package:coin_manager/screens/account_management_screen.dart';
import 'package:coin_manager/screens/all_transactions_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart' hide Transaction;

Account _account(int id, String name, double balance,
        {AccountType type = AccountType.checking,
        double? limit,
        bool isDefault = false}) =>
    Account(
      id: id,
      name: name,
      icon: 'payment',
      color: '#2196F3',
      type: type,
      initialBalance: 0,
      currentBalance: balance,
      creditLimit: limit,
      currency: 'USD',
      isDefault: isDefault,
      createdOn: DateTime(2026),
      modifiedOn: DateTime(2026),
    );

class _Accounts extends AccountProvider {
  _Accounts(this.rows);
  final List<Account> rows;
  final deleted = <(int, int?)>[];
  final saved = <Account>[];
  int transactionCount = 3;

  @override
  bool get isLoaded => true;
  @override
  String get baseCurrency => 'USD';
  @override
  List<Account> get accounts => rows;
  @override
  Account? getAccountById(int id) =>
      rows.where((a) => a.id == id).firstOrNull;
  @override
  double get totalAssets => rows
      .where((a) => !a.isLiability)
      .fold(0, (s, a) => s + a.currentBalance);
  @override
  double get totalLiabilities =>
      rows.where((a) => a.isLiability).fold(0, (s, a) => s + a.currentBalance);
  @override
  double get netWorth => totalAssets - totalLiabilities;
  @override
  bool get hasCreditCardsWithLimit => true;
  @override
  double get totalCreditLimit => 1500;
  @override
  double get totalCreditUsed => 40;
  @override
  double get totalCreditAvailable => 1460;
  @override
  Future<void> loadAccounts() async {}
  @override
  Future<void> loadRates(String base) async {}
  @override
  Future<bool> updateAccount(Account account, {double? previousBalance}) async {
    saved.add(account);
    return true;
  }

  @override
  Future<int> transactionCountFor(int accountId) async => transactionCount;
  @override
  Future<bool> deleteAccount(int accountId, {int? reassignToAccountId}) async {
    deleted.add((accountId, reassignToAccountId));
    return true;
  }
}

class _Debts extends DebtProvider {
  _Debts(this.position);
  final double position;
  @override
  double get netPosition => position;
}

class _Categories extends CategoryProvider {
  @override
  Future<void> fetchAllCategories() async {}
}

class _Transactions extends TransactionProvider {
  @override
  List<Transaction> get transactions => [
        Transaction(
          id: 't',
          amount: 20,
          categoryId: 1,
          accountId: 1,
          title: 'Lunch',
          date: DateTime.now(),
          isExpense: true,
          createdOn: DateTime.now(),
          modifiedOn: DateTime.now(),
        ),
      ];
  @override
  double baseAmount(Transaction t) => t.amount;
  @override
  Future<void> loadTransactionsFromDB(
      {bool? isExpense, DateTime? startDate, DateTime? endDate,
      DateTime? totalsStartDate,
      DateTime? totalsEndDate}) async {}
}

Debt _loan(DateTime createdOn, {double paid = 0}) => Debt(
      id: 'loan',
      title: 'Loan',
      amount: 12000,
      amountPaid: paid,
      debtorName: 'Lender',
      isLiability: true,
      interestRate: 12,
      isRecurring: true,
      recurringAmount: 1000,
      status: DebtStatus.active,
      createdOn: createdOn,
      modifiedOn: createdOn,
    );

DebtPayment _payment(String id, DateTime date) => DebtPayment(
    id: id, debtId: 'loan', amount: 1000, paymentDate: date, createdOn: date);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  // The placeholder test font is far wider than the app's own.
  setUpAll(() async {
    final loader = FontLoader('Inter');
    for (final weight in ['Regular', 'SemiBold', 'Bold', 'ExtraBold']) {
      loader.addFont(Future.value(ByteData.sublistView(
          File('assets/fonts/Inter-$weight.ttf').readAsBytesSync())));
    }
    await loader.load();
  });

  test('a loan is replayed month by month and ends at what is owed now', () {
    final payments = [
      _payment('a', DateTime(2026, 1, 15)),
      _payment('b', DateTime(2026, 2, 15)),
    ];
    final loan = _loan(DateTime(2026, 3), paid: 2000)
      ..applyInterest([for (final p in payments) p.amount]);
    expect(loan.remainingAt(DateTime(2025, 12, 31), payments), 12000);
    // 1% interest, then the payment.
    expect(loan.remainingAt(DateTime(2026, 1, 31), payments), 11120);
    expect(loan.remainingAt(DateTime(2026, 2, 28), payments),
        closeTo(loan.getRemainingAmount(), 0.001));
  });

  test('past net worth counts a loan from its first payment', () async {
    await DebtDBHelper.resetForTests();
    addTearDown(DebtDBHelper.resetForTests);
    final db = DebtDBHelper();
    await db.openInMemoryDatabaseForTests();
    await db.insertDebt(_loan(DateTime(2026, 3)));
    await db.recordPayment(_payment('b', DateTime(2026, 2, 15)));
    await db.recordPayment(_payment('a', DateTime(2026, 1, 15)));
    final debts = DebtProvider();
    await debts.loadDebtsFromDB();
    expect(await debts.netPositionAt(DateTime(2025, 12, 31)), 0);
    expect(await debts.netPositionAt(DateTime(2026, 1, 31)), -11120);
    expect(await debts.netPositionAt(DateTime(2026, 4)),
        closeTo(debts.netPosition, 0.001));
  });

  late _Accounts accounts;

  Future<void> open(WidgetTester tester, Widget screen,
      {double loans = 0, Object? arguments, double textScale = 1}) async {
    tester.view.physicalSize = const Size(411, 914);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({
      'currencyCode': 'USD',
      'currencySymbol': r'$',
      'enableNotifications': false,
    });
    final settings = SettingsProvider();
    await settings.ready;
    addTearDown(settings.dispose);
    await tester.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider<AccountProvider>.value(value: accounts),
        ChangeNotifierProvider<DebtProvider>(create: (_) => _Debts(loans)),
        ChangeNotifierProvider<CategoryProvider>(create: (_) => _Categories()),
        ChangeNotifierProvider<TransactionProvider>(
            create: (_) => _Transactions()),
        ChangeNotifierProvider.value(value: settings),
      ],
      child: MaterialApp(
        theme: ThemeData(fontFamily: 'Inter'),
        builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!),
        routes: {AccountFormScreen.routeName: (_) => const AccountFormScreen()},
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(
                settings: RouteSettings(arguments: arguments),
                builder: (_) => screen,
              ),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  List<Account> sample() => [
        _account(1, 'Main', 500, isDefault: true),
        _account(2, 'Rent account', -200),
        _account(3, 'Open card', 70, type: AccountType.creditCard),
        _account(4, 'Limit card', 30,
            type: AccountType.creditCard, limit: 1000),
        _account(5, 'New card', 10,
            type: AccountType.creditCard, limit: 500),
      ];

  testWidgets('net worth includes loans, and says what it leaves out',
      (tester) async {
    accounts = _Accounts(sample());
    await open(tester, const AccountManagementScreen(), loans: -5000);
    // 500 - 200 - 70 - 30 - 10 - 5000
    expect(find.textContaining('4,810.00'), findsOneWidget);
    expect(find.text('Loans owed'), findsOneWidget);
    expect(find.textContaining('Not counted: Open card'), findsOneWidget);
    await tester.drag(find.byType(ListView), const Offset(0, -300));
    await tester.pumpAndSettle();
    expect(find.text('no starting balance'), findsOneWidget);
    expect(find.text('overdrawn'), findsNothing,
        reason: 'it opened at zero, so nothing says it is');
    expect(find.textContaining('Enter your real balance'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the account screen fits large text', (tester) async {
    accounts = _Accounts(sample());
    await open(tester, const AccountManagementScreen(),
        loans: -5000, textScale: 1.5);
    await tester.drag(find.byType(ListView), const Offset(0, -3000));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('every card shows what is owed, and its button is reachable',
      (tester) async {
    accounts = _Accounts(sample());
    await open(tester, const AccountManagementScreen());
    expect(find.text('Loans owed'), findsNothing);
    await tester.drag(find.byType(ListView), const Offset(0, -3000));
    await tester.pumpAndSettle();
    expect(find.text('owed'), findsNWidgets(3));
    expect(find.textContaining('490.00 available of'), findsOneWidget);

    await tester.tap(find.text('Pay card').last);
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('Pay all'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(TextField, '10.00'), findsOneWidget);
  });

  testWidgets('tapping an account opens its own list, the pencil edits it',
      (tester) async {
    accounts = _Accounts(sample());
    await open(tester, const AccountManagementScreen());
    await tester.tap(find.byTooltip('Edit Main'));
    await tester.pumpAndSettle();
    expect(find.byType(AccountFormScreen), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    await tester.tap(find.text('Main'));
    await tester.pumpAndSettle();
    expect(find.byType(AllTransactionsScreen), findsOneWidget);
    expect(find.widgetWithText(AppBar, 'Main'), findsOneWidget);
    expect(find.textContaining('Started at'), findsOneWidget);
    expect(find.textContaining('Balance \$500.00'), findsOneWidget);
  });

  testWidgets('a mistyped or cleared balance is not saved as zero',
      (tester) async {
    accounts = _Accounts(sample());
    await open(tester, const AccountFormScreen(), arguments: 1);
    final balance = find.widgetWithText(TextFormField, '500.00');
    final save = find.text('Update Account');
    for (final (typed, message) in [
      ('1.2.3', 'Enter a valid amount'),
      ('', 'Enter the balance, or 0'),
    ]) {
      await tester.enterText(
          typed == '1.2.3'
              ? balance
              : find.widgetWithText(TextFormField, '1.2.3'),
          typed);
      await tester.ensureVisible(save);
      await tester.pumpAndSettle();
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(find.text(message).hitTestable(), findsOneWidget);
      expect(accounts.saved, isEmpty);
    }
  });

  testWidgets('the default account explains why it stays', (tester) async {
    accounts = _Accounts(sample());
    await open(tester, const AccountFormScreen(), arguments: 1);
    expect(tester.widget<Switch>(find.byType(Switch)).onChanged, isNull);
    await tester.tap(find.byTooltip('Delete account'));
    await tester.pumpAndSettle();
    expect(find.textContaining('This is your default account'), findsOneWidget);
    expect(accounts.deleted, isEmpty);
  });

  testWidgets('moving or deleting transactions asks once more',
      (tester) async {
    accounts = _Accounts(sample());
    await open(tester, const AccountFormScreen(), arguments: 2);
    Future<void> pick(String choice) async {
      await tester.tap(find.byTooltip('Delete account'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(choice));
      await tester.pumpAndSettle();
    }

    await pick('Delete them too');
    expect(find.textContaining('and its 3 transactions?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(accounts.deleted, isEmpty);

    await pick('Main');
    expect(find.textContaining('Move 3 transactions to Main'), findsOneWidget);
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(accounts.deleted, [(2, 1)]);
  });
}
