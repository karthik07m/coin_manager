import 'package:coin_manager/models/account.dart';
import 'package:coin_manager/models/ai_intent.dart';
import 'package:coin_manager/models/category.dart';
import 'package:coin_manager/models/transaction.dart';
import 'package:coin_manager/providers/ai_assistant_provider.dart';
import 'package:coin_manager/providers/transaction_provider.dart';
import 'package:coin_manager/services/ai_local_parser.dart';
import 'package:flutter_test/flutter_test.dart';

/// Records what the chat asked for instead of touching a database.
class _Ledger extends TransactionProvider {
  final transfers = <double>[];
  final deleted = <String>[];

  @override
  Future<void> addTransfer({
    required int fromAccountId,
    required int toAccountId,
    required double amount,
    required DateTime date,
    String note = '',
  }) async =>
      transfers.add(amount);

  @override
  Future<void> addTransaction(Transaction transaction) async {}

  @override
  Future<void> deleteTransaction(String id, {bool deleteReceipt = true}) async =>
      deleted.add(id);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final categories = [
    Category(id: 1, name: 'Food', icon: '', isExpense: true),
    Category(id: 2, name: 'Bill', icon: '', isExpense: true),
    Category(id: 3, name: 'Transport', icon: '', isExpense: true),
    Category(id: 9, name: 'Salary', icon: '', isExpense: false),
  ];
  final accounts = [
    for (final (id, name) in [(1, 'Cash'), (2, 'Chase')])
      Account(
        id: id,
        name: name,
        icon: '',
        color: '#4CAF50',
        type: AccountType.checking,
        currentBalance: 100,
        isDefault: id == 1,
        createdOn: DateTime(2026),
        modifiedOn: DateTime(2026),
      ),
  ];

  late _Ledger ledger;
  late AiAssistantProvider chat;
  var found = <Transaction>[];

  setUp(() {
    ledger = _Ledger();
    found = [];
    chat = AiAssistantProvider(
      lastCategoryFor: (_, __) async => null,
      findTransactions: (_, __, ___) async => found,
    );
  });

  Future<String> say(String message) async {
    await chat.submitMessage(
      message: message,
      aiEnabled: false,
      functionUrl: '',
      currencySymbol: r'$',
      currencyCode: 'USD',
      categories: categories,
      accounts: accounts,
      transactionProvider: ledger,
    );
    return chat.messages.last.text;
  }

  Transaction coffee(String id, int day) => Transaction.createNew(
        id: id,
        title: 'Coffee',
        amount: 5,
        categoryId: 1,
        accountId: 1,
        date: DateTime(2026, 12, day),
        isExpense: true,
      );

  group('a waiting transfer', () {
    test('is not confirmed by "yes" or "ok" hiding inside another word',
        () async {
      for (final message in ['book 20', 'chart for yesterday', 'broke']) {
        await say('transfer 50 from chase to cash');
        await say(message);
        expect(ledger.transfers, isEmpty, reason: message);
      }
    });

    test('still moves on a real yes, and stops on a real no', () async {
      await say('transfer 50 from chase to cash');
      await say('no');
      expect(ledger.transfers, isEmpty);
      await say('transfer 50 from chase to cash');
      await say('Yes!');
      expect(ledger.transfers, [50]);
    });
  });

  test('undo after a transfer or delete leaves the older expense alone',
      () async {
    await say('coffee 5');
    await say('yes');
    await say('transfer 50 from chase to cash');
    await say('confirm');
    expect(await say('undo'), contains('Nothing to undo'));
    expect(ledger.deleted, isEmpty);

    await say('coffee 5');
    await say('yes');
    found = [coffee('old', 1)];
    await say('delete coffee');
    await say('yes');
    await say('undo');
    expect(ledger.deleted, ['old']);
  });

  test('several matches offer each day, keeping the new amount', () async {
    found = [coffee('a', 14), coffee('b', 6)];
    await say('change coffee to 25');
    final chip = chat.messages.last.suggestions.first;
    expect(chip, 'Change coffee on Dec 14, 2026 to 25.00');
    found = [coffee('a', 14)];
    expect(await say(chip), contains(r'to $25.00?'));

    found = [coffee('a', 14), coffee('b', 14)];
    expect(await say('delete coffee'), contains('same day'));
    expect(chat.messages.last.suggestions, isEmpty);
  });

  group('parser', () {
    AiIntent? parse(String m) => AiLocalParser()
        .tryParse(message: m, categories: categories, accounts: accounts);
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);

    test('periods it used to ignore are honoured', () {
      final months = parse('how much on food last 3 months')!.summaryRequest!;
      expect(months.startDate, DateTime(now.year, now.month - 3, now.day + 1));
      expect(months.endDate, today);

      final friday = parse('how much did I spend last friday')!.summaryRequest!;
      expect(friday.startDate.weekday, DateTime.friday);
      expect(friday.startDate, friday.endDate);
      expect(friday.metric, AiSummaryMetric.totalSpending);

      final weekend =
          parse('how much did I spend this weekend')!.summaryRequest!;
      expect(weekend.startDate.weekday, DateTime.saturday);
      expect(weekend.endDate.weekday, DateTime.sunday);
      expect(weekend.metric, AiSummaryMetric.totalSpending);

      expect(parse('spending last week')?.summaryRequest?.metric,
          AiSummaryMetric.totalSpending);
    });

    test('questions reach the answer that fits them', () {
      expect(parse('how much money do I have')?.type,
          AiIntentType.accountQuery);
      expect(parse('how much money do I have left')?.summaryRequest?.metric,
          AiSummaryMetric.netBalance);
      expect(parse('am I overspending?')?.type, AiIntentType.budgetQuery);
      expect(parse('what bills are coming up?')?.summaryRequest?.metric,
          AiSummaryMetric.upcomingRecurring);
      expect(parse('where is my money going?')?.summaryRequest?.metric,
          AiSummaryMetric.spendingHabits);
    });

    test('money given to the user is income; loans are not food', () {
      expect(parse('got 200 from mom')?.transaction?.isExpense, isFalse);
      expect(parse('mom gave me 200')?.transaction?.isExpense, isFalse);
      expect(parse('got coffee 5')?.transaction?.isExpense, isTrue);
      expect(parse('lent sam 100')?.type, AiIntentType.unsupported);
      expect(parse('how much do I owe')?.type, AiIntentType.unsupported);
    });

    test('two payments in one message are not merged into one', () {
      for (final m in ['spent 20 on lunch and 15 on uber', 'lunch 20 and uber 15']) {
        expect(parse(m)?.type, AiIntentType.unsupported, reason: m);
      }
      expect(parse('2 coffees 12')?.transaction?.amount, 12);
      expect(parse('bread and milk 20')?.transaction?.amount, 20);
      expect(parse(r'spent $1,200 on rent and water')?.transaction?.amount, 1200);
    });

    test('short merchant names match whole words only', () {
      expect(parse('hola'), isNull);
      expect(parse('steam 20')?.transaction?.categoryId, isNull);
      expect(parse('ola 20')?.transaction?.categoryId, 3);
      expect(parse('teas 20')?.transaction?.categoryId, 1);
    });
  });
}
