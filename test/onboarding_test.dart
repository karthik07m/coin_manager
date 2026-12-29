import 'package:coin_manager/models/account.dart';
import 'package:coin_manager/models/category.dart';
import 'package:coin_manager/models/transaction.dart';
import 'package:coin_manager/providers/account_provider.dart';
import 'package:coin_manager/providers/category_provider.dart';
import 'package:coin_manager/providers/monthly_budget_provider.dart';
import 'package:coin_manager/providers/settings_provider.dart';
import 'package:coin_manager/providers/transaction_provider.dart';
import 'package:coin_manager/screens/onboarding_screen.dart';
import 'package:coin_manager/utilities/constants.dart';
import 'package:coin_manager/widgets/calculator_field.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Transactions extends TransactionProvider {
  final saved = <Transaction>[];
  @override
  Future<void> addTransaction(Transaction transaction) async =>
      saved.add(transaction);
}

class _Accounts extends AccountProvider {
  @override
  final accounts = [
    for (final (id, name, type) in [
      (1, 'Cash', AccountType.cash),
      (2, 'Bank Account', AccountType.checking),
      (3, 'Credit Card', AccountType.creditCard),
    ])
      Account(
        id: id,
        name: name,
        type: type,
        icon: '',
        color: '#4CAF50',
        isDefault: id == 1,
        createdOn: DateTime(2026),
        modifiedOn: DateTime(2026),
      ),
  ];
  @override
  bool get isLoaded => true;
  @override
  Future<void> loadAccounts() async {}
}

class _Categories extends CategoryProvider {
  @override
  List<Category> get categories =>
      [Category(id: 1, name: 'Food', icon: '', isExpense: true)];
  @override
  Future<void> fetchAllCategories() async {}
}

class _Budgets extends MonthlyBudgetProvider {
  double? total;
  @override
  Future<void> setTotalBudget(String month, double amount) async =>
      total = amount;
  @override
  Future<void> setBudget(String category, String month, double amount) async {}
}

void main() {
  test('currency follows the phone region', () {
    expect(currencyForCountry('IN').code, 'INR');
    expect(currencyForCountry('US').code, 'USD');
    expect(currencyForCountry('DE').code, 'EUR');
    expect(currencyForCountry('BR').code, 'USD');
    expect(currencyForCountry(null).code, 'USD');
  });

  late _Transactions transactions;
  late _Budgets budgets;
  late SettingsProvider settings;

  Future<void> settle(WidgetTester tester) => tester.pumpAndSettle();

  Future<void> tap(WidgetTester tester, String text) async {
    await tester.ensureVisible(find.text(text).last);
    await tester.tap(find.text(text).last);
    await settle(tester);
  }

  Future<void> openIncomeStep(WidgetTester tester,
      {Size size = const Size(600, 900), double textScale = 1}) async {
    SharedPreferences.setMockInitialValues({'isFirstLaunch': true});
    // The test font is about twice as wide as the real one.
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    tester.platformDispatcher.localeTestValue = const Locale('en', 'GB');
    addTearDown(tester.platformDispatcher.clearLocaleTestValue);
    transactions = _Transactions();
    budgets = _Budgets();
    settings = SettingsProvider();
    await tester.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider<TransactionProvider>.value(value: transactions),
        ChangeNotifierProvider<AccountProvider>(create: (_) => _Accounts()),
        ChangeNotifierProvider<CategoryProvider>(create: (_) => _Categories()),
        ChangeNotifierProvider<MonthlyBudgetProvider>.value(value: budgets),
        ChangeNotifierProvider.value(value: settings),
      ],
      child: MaterialApp(
        initialRoute: '/setup',
        onGenerateInitialRoutes: (_) => [
          MaterialPageRoute(builder: (_) => const OnboardingScreen()),
        ],
        builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!),
        routes: {'/': (_) => const Text('home')},
      ),
    ));
    await settle(tester);
    // The example month has played to its end.
    expect(find.text('£2,483'), findsOneWidget);
    await tap(tester, 'Get started');
  }

  Future<void> enterIncome(WidgetTester tester) async {
    await tester.tap(find.byType(CalculatorTextFormField));
    await settle(tester);
    for (final key in ['4', '0', '0', '0']) {
      await tester.tap(find.text(key).last);
      await tester.pump();
    }
    await tap(tester, 'Done');
  }

  Future<void> finish(WidgetTester tester,
      {String button = 'Finish setup'}) async {
    await tap(tester, button);
    await tap(tester, 'No thanks');
    expect(find.text('home'), findsOneWidget);
    expect(settings.isFirstLaunch, isFalse);
    // Reminders are on by default, so a no has to be saved.
    expect(settings.enableNotifications, isFalse);
  }

  testWidgets('income can be skipped', (tester) async {
    await openIncomeStep(tester);
    await finish(tester, button: 'Skip for now');
    expect(settings.currencyCode, 'GBP');
    expect(transactions.saved, isEmpty);
    expect(budgets.total, isNull);
  });

  testWidgets('income goes to the bank account and is shown first',
      (tester) async {
    await openIncomeStep(tester);
    await enterIncome(tester);
    expect(find.text('Credit Card'), findsNothing);
    await tap(tester, 'Continue');
    // The one category gets the whole budget: 4000 less 20%.
    expect(find.text('Food'), findsOneWidget);
    expect(find.text('£3,200'), findsNWidgets(2));
    await finish(tester);
    final income = transactions.saved.single;
    expect((income.amount, income.accountId, income.isRecurring),
        (4000.0, 2, false));
    expect(budgets.total, 3200);
  });

  testWidgets('this month can be left out, monthly pay starts next month',
      (tester) async {
    await openIncomeStep(tester);
    await enterIncome(tester);
    await tap(tester, 'Cash');
    await tap(tester, "Add this month's income");
    await tap(tester, 'Add it every month');
    await tap(tester, 'Continue');
    await finish(tester);
    final income = transactions.saved.single;
    final now = DateTime.now();
    expect((income.accountId, income.isRecurring), (1, true));
    expect(DateUtils.dateOnly(income.date), DateTime(now.year, now.month + 1));
    // Otherwise Home would add the same income a second time.
    expect(settings.recurIncome, isFalse);
  });

  testWidgets('nothing is added when both switches are off', (tester) async {
    await openIncomeStep(tester);
    await enterIncome(tester);
    await tap(tester, "Add this month's income");
    await tap(tester, 'Continue');
    await finish(tester);
    expect(transactions.saved, isEmpty);
    expect(budgets.total, 3200);
  });

  testWidgets('another currency can be picked and Back keeps the answers',
      (tester) async {
    await openIncomeStep(tester);
    await tap(tester, 'Currency');
    await tester.enterText(find.byType(TextField), 'indian');
    await settle(tester);
    await tap(tester, 'Indian Rupee');
    await enterIncome(tester);
    await tap(tester, 'Continue');
    expect(find.text('2 of 2'), findsOneWidget);

    // The phone's own Back goes one step back instead of closing the app.
    await tester.binding.handlePopRoute();
    await settle(tester);
    expect(find.text('1 of 2'), findsOneWidget);
    expect(find.text('₹4000'), findsOneWidget);
    await tester.tap(find.byTooltip('Back'));
    await settle(tester);
    expect(find.text('I already use Coinly'), findsOneWidget);

    await tap(tester, 'Get started');
    await tap(tester, 'Continue');
    await finish(tester);
    expect(settings.currencyCode, 'INR');
  });

  testWidgets('fits a small phone with large text', (tester) async {
    await openIncomeStep(tester, size: const Size(320, 568), textScale: 1.3);
    await tap(tester, 'Skip for now');
    await tap(tester, 'No thanks');
    expect(tester.takeException(), isNull);
  });
}
