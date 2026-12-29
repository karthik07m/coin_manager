import 'package:coin_manager/models/account.dart';
import 'package:coin_manager/providers/account_provider.dart';
import 'package:coin_manager/providers/settings_provider.dart';
import 'package:coin_manager/providers/transaction_provider.dart';
import 'package:coin_manager/screens/account_form_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Accounts extends AccountProvider {
  final saved = <double>[];
  final account = Account(
    id: 1,
    name: 'Bank',
    icon: 'payment',
    color: '#2196F3',
    initialBalance: 0,
    currentBalance: -50,
    createdOn: DateTime(2026),
    modifiedOn: DateTime(2026),
  );
  @override
  List<Account> get accounts => [account];
  @override
  Account? getAccountById(int id) => account;
  @override
  Future<bool> updateAccount(Account account, {double? previousBalance}) async {
    saved.add(account.initialBalance);
    return true;
  }
}

void main() {
  late _Accounts accounts;

  Future<void> open(WidgetTester tester) async {
    tester.view.physicalSize = const Size(500, 2600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final settings = SettingsProvider();
    await settings.ready;
    addTearDown(settings.dispose);
    accounts = _Accounts();
    await tester.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider<AccountProvider>.value(value: accounts),
        ChangeNotifierProvider(create: (_) => TransactionProvider()),
        ChangeNotifierProvider.value(value: settings),
      ],
      child: MaterialApp(
        routes: {AccountFormScreen.routeName: (_) => const AccountFormScreen()},
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => Navigator.pushNamed(
                context, AccountFormScreen.routeName,
                arguments: 1),
            child: const Text('open'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  Future<void> back(WidgetTester tester) async {
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
  }

  final form = find.byType(AccountFormScreen);

  testWidgets('leaving an untouched account does not ask', (tester) async {
    await open(tester);
    await back(tester);
    expect(find.text('Discard changes?'), findsNothing);
    expect(form, findsNothing);
  });

  testWidgets('an unsaved balance asks before it is lost', (tester) async {
    await open(tester);
    await tester.enterText(find.widgetWithText(TextFormField, '-50.00'), '900');
    await back(tester);
    expect(find.text('Discard changes?'), findsOneWidget);
    await tester.tap(find.text('Keep editing'));
    await tester.pumpAndSettle();
    expect(form, findsOneWidget);
    expect(find.text('900'), findsOneWidget);

    await back(tester);
    await tester.tap(find.text('Discard'));
    await tester.pumpAndSettle();
    expect(form, findsNothing);
    expect(accounts.saved, isEmpty);
  });

  testWidgets('saving closes the screen without asking', (tester) async {
    await open(tester);
    await tester.enterText(find.widgetWithText(TextFormField, '-50.00'), '900');
    await tester.tap(find.text('Update Account'));
    await tester.pumpAndSettle();
    expect(find.text('Discard changes?'), findsNothing);
    expect(form, findsNothing);
    expect(accounts.saved, [950], reason: '900 now, after 50 already spent');
  });
}
