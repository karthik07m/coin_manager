import 'dart:io';
import 'package:flutter/material.dart';
import '../db/category_db_helper.dart';
import '../db/receipt_db_helper.dart';
import '../services/bill_reminder_scheduler.dart';
import '../utilities/id_generator.dart';
import '../utilities/financial_year.dart';
import '../models/category.dart' as models;
import '../models/category_amount.dart';
import '../utilities/constants.dart';
import '../models/transaction.dart';
import '../models/activity_log.dart';
import '../services/activity_logger.dart';
import '../services/review_service.dart';
import '../db/transaction_db_helper.dart';
import '../db/debt_db_helper.dart';

/// Thrown when a transfer is attempted between accounts holding different
/// currencies. Transfers carry a single amount across both legs, so mixing
/// currencies would misstate one side of the move.
class TransferCurrencyMismatch implements Exception {
  final String fromCurrency;
  final String toCurrency;

  const TransferCurrencyMismatch(this.fromCurrency, this.toCurrency);

  @override
  String toString() =>
      'Transfers must use one currency — this moves $fromCurrency to '
      '$toCurrency. Record it as an expense and a matching income instead.';
}

class TransactionProvider extends ChangeNotifier {
  final List<Transaction> _transactions = [];
  bool isTransactionsLoaded = false; // Add this property
  double totalExpenses = 0.0;
  double totalIncome = 0.0;
  final TransactionDBHelper _dbHelper = TransactionDBHelper();

  List<Transaction> get transactions => _transactions;
  List<Transaction> _upcomingTransactions = [];
  List<Transaction> get upcomingTransactions => _upcomingTransactions;
  List<CategoryAmount> categories = [];

  /// Hook fired after any mutation that changes account balances (add / edit /
  /// delete / transfer). Wired to AccountProvider.refreshBalances() in main so
  /// account balances, net worth, and available credit stay live without the
  /// user needing to reopen the accounts screen.
  Future<void> Function()? onBalancesAffected;

  Future<void> _notifyBalancesAffected() async {
    final cb = onBalancesAffected;
    if (cb != null) await cb();
  }

  /// Resolves a transaction's amount into the base currency (wired to
  /// AccountProvider in main). Null / base-currency accounts return the raw
  /// amount, so single-currency reporting is unchanged.
  double Function(int accountId, double amount)? baseAmountResolver;

  /// A transaction's amount expressed in the user's base currency.
  double baseAmount(Transaction t) => baseAmountResolver == null
      ? t.amount
      : baseAmountResolver!(t.accountId, t.amount);

  /// Resolves the currency an account holds (wired to AccountProvider in
  /// main). Used to keep both legs of a transfer in the same currency.
  String Function(int accountId)? accountCurrencyResolver;

  DateTime? _lastTotalsStart;
  DateTime? _lastTotalsEnd;

  /// Recompute totals/category amounts for the last-used range and notify.
  /// Called when FX rates load so converted figures refresh.
  Future<void> reapplyRates() async {
    if (_lastTotalsStart != null && _lastTotalsEnd != null) {
      _updateTotalsForMonth(_lastTotalsStart!, _lastTotalsEnd!);
    }
    await _calculateCategoryAmounts();
    notifyListeners();
  }

  // Previous month comparison
  double _previousMonthExpenses = 0.0;

  double get previousMonthExpenses => _previousMonthExpenses;

  Future<void> Function()? _lastLoad;

  /// Re-runs the last load, e.g. after cloud sync brought in changes.
  Future<void> reload() async {
    await _lastLoad?.call();
    await loadUpcomingTransactions();
  }

  Future<void> loadTransactionsFromDB({
    bool? isExpense,
    DateTime? startDate,
    DateTime? endDate,
    // Totals can be scoped narrower than the loaded range, so a screen can
    // prefetch adjacent months without skewing month totals for consumers.
    DateTime? totalsStartDate,
    DateTime? totalsEndDate,
  }) async {
    _lastLoad = () => loadTransactionsFromDB(
          isExpense: isExpense,
          startDate: startDate,
          endDate: endDate,
          totalsStartDate: totalsStartDate,
          totalsEndDate: totalsEndDate,
        );
    List<Transaction> transactionsFromDB =
        await _dbHelper.getTransactionsByType(
      isExpense: isExpense,
      startDate: startDate,
      endDate: endDate,
    );

    // Filter out future transactions - only show transactions on or before today
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day, 23, 59, 59);

    final filteredTransactions = transactionsFromDB
        .where((transaction) => !transaction.date.isAfter(today))
        .toList();

    _transactions.clear();
    _transactions.addAll(filteredTransactions);

    _updateTotalsForMonth(totalsStartDate ?? startDate ?? DateTime.now(),
        totalsEndDate ?? endDate ?? DateTime.now());
    await _calculateCategoryAmounts(); // Await to avoid double-notify race
    isTransactionsLoaded = true; // Set to true after loading
    notifyListeners();
  }

  Future<void> loadUpcomingTransactions({bool notify = true}) async {
    _upcomingTransactions = await _dbHelper.getUpcomingRecurringTransactions();
    // Also load all transactions to ensure total is accurate
    _allUpcomingTransactions =
        await _dbHelper.getAllUpcomingRecurringTransactions();
    if (notify) {
      notifyListeners();
    }
  }

  // For full-screen view - all upcoming transactions
  List<Transaction> _allUpcomingTransactions = [];
  List<Transaction> get allUpcomingTransactions => _allUpcomingTransactions;

  /// Total still due this month. Expenses only — the upcoming list also
  /// carries recurring income, and netting the two would produce a figure
  /// that is neither "what I owe" nor "what I'll receive".
  double get totalUpcomingAmount {
    return _allUpcomingTransactions
        .where((transaction) => transaction.isExpense)
        .fold<double>(0.0, (sum, transaction) => sum + transaction.amount);
  }

  Future<void> loadAllUpcomingTransactions({bool notify = true}) async {
    _allUpcomingTransactions =
        await _dbHelper.getAllUpcomingRecurringTransactions();
    debugPrint(
        '📅 loadAllUpcomingTransactions: Loaded ${_allUpcomingTransactions.length} transactions');
    if (notify) {
      notifyListeners();
    }
  }

  Future<Transaction?> getTransactionById(String id) async {
    return await _dbHelper.getTransactionById(id);
  }

  /// Category most recently used for a transaction with this exact title,
  /// so the form can auto-suggest it for repeated titles (e.g. "Starbucks").
  Future<int?> getLastCategoryForTitle(String title, bool isExpense) async {
    return await _dbHelper.getLastCategoryIdForTitle(title, isExpense);
  }

  /// Category of the most recently added transaction of this type.
  Future<int?> getLastCategoryId(bool isExpense) =>
      _dbHelper.getLastCategoryId(isExpense);

  Future<void> addTransaction(Transaction transaction) async {
    if (transaction.isRecurring) {
      transaction.recurrenceId ??= transaction.id;
    }

    if (await _dbHelper.insertTransaction(transaction) == -1) {
      throw StateError('Could not save transaction');
    }
    _transactions.add(transaction);

    DateTime startDate =
        DateTime(transaction.date.year, transaction.date.month, 1);
    DateTime endDate =
        DateTime(transaction.date.year, transaction.date.month + 1, 0);

    _updateTotalsForMonth(startDate, endDate);
    await _calculateCategoryAmounts(); // Await to avoid double-notify race
    await loadUpcomingTransactions(notify: false); // Refresh upcoming payments
    notifyListeners(); // Single notify after ALL data is ready
    await _notifyBalancesAffected();
    ActivityLogger().created(ActivityEntity.transaction, transaction.title,
        amount: transaction.amount);

    // Trigger in-app review check after successful transaction creation
    ReviewService.instance.registerSignificantEvent();

    // Only recurring bills feed the reminder scheduler; skip the churn on
    // ordinary one-off transactions.
    if (transaction.isRecurring) BillReminderScheduler().reschedule();
  }

  /// Records a money movement between two accounts as a single transfer row.
  Future<void> addTransfer({
    required int fromAccountId,
    required int toAccountId,
    required double amount,
    required DateTime date,
    String note = '',
  }) async {
    // A transfer is stored as a single row whose amount is subtracted from the
    // source and added to the destination. If the two accounts held different
    // currencies that one number would be booked at two different values,
    // silently creating or destroying money — so refuse it outright.
    final resolve = accountCurrencyResolver;
    if (resolve != null) {
      final fromCurrency = resolve(fromAccountId);
      final toCurrency = resolve(toAccountId);
      if (fromCurrency != toCurrency) {
        throw TransferCurrencyMismatch(fromCurrency, toCurrency);
      }
    }

    final transfer = Transaction.createTransfer(
      id: newId(),
      amount: amount,
      fromAccountId: fromAccountId,
      toAccountId: toAccountId,
      date: date,
      title: note,
    );
    await _dbHelper.insertTransaction(transfer);
    _transactions.add(transfer);

    final startDate = DateTime(date.year, date.month, 1);
    final endDate = DateTime(date.year, date.month + 1, 0);
    _updateTotalsForMonth(startDate, endDate);
    await _calculateCategoryAmounts();
    notifyListeners();
    await _notifyBalancesAffected();
  }

  Future<void> updateTransaction(Transaction transaction) async {
    final existingTransaction =
        await _dbHelper.getTransactionById(transaction.id);
    final shouldRefreshRecurringSeries = existingTransaction != null &&
        _shouldRefreshRecurringSeries(existingTransaction, transaction);

    if (transaction.isRecurring) {
      transaction.recurrenceId ??=
          existingTransaction?.recurrenceId ?? transaction.id;
    } else {
      transaction.recurrenceId = null;
    }

    if (shouldRefreshRecurringSeries) {
      await _dbHelper.deleteFutureRecurringInstances(
        existingTransaction,
        excludeId: transaction.id,
      );
    }

    if (await _dbHelper.updateTransaction(transaction) <= 0) {
      throw StateError('Could not update transaction');
    }

    int index = _transactions.indexWhere((t) => t.id == transaction.id);
    if (index != -1) {
      _transactions[index] = transaction;
    }

    if (transaction.isRecurring && shouldRefreshRecurringSeries) {
      await checkAndGenerateRecurringTransactions();
    }

    DateTime startDate =
        DateTime(transaction.date.year, transaction.date.month, 1);
    DateTime endDate =
        DateTime(transaction.date.year, transaction.date.month + 1, 0);

    _updateTotalsForMonth(startDate, endDate);
    await _calculateCategoryAmounts(); // Await to avoid double-notify race
    await loadUpcomingTransactions(notify: false); // Refresh upcoming payments
    notifyListeners(); // Single notify after ALL data is ready
    await _notifyBalancesAffected();
    ActivityLogger().updated(ActivityEntity.transaction, transaction.title,
        amount: transaction.amount);
    if (transaction.isRecurring) BillReminderScheduler().reschedule();
  }

  bool _shouldRefreshRecurringSeries(
    Transaction existingTransaction,
    Transaction updatedTransaction,
  ) {
    if (!existingTransaction.isRecurring) {
      return false;
    }

    if (!updatedTransaction.isRecurring) {
      return true;
    }

    return existingTransaction.date.day != updatedTransaction.date.day ||
        existingTransaction.title != updatedTransaction.title ||
        existingTransaction.amount != updatedTransaction.amount ||
        existingTransaction.categoryId != updatedTransaction.categoryId ||
        existingTransaction.accountId != updatedTransaction.accountId ||
        existingTransaction.isExpense != updatedTransaction.isExpense;
  }

  /// Deletes a receipt's DB row and its image file. Failures are logged but
  /// never abort the caller — a missing file must not block a delete.
  Future<void> _deleteReceipt(String receiptId) async {
    try {
      final receiptDb = ReceiptDBHelper();
      final receipt = await receiptDb.getReceiptById(receiptId);
      if (receipt != null) {
        final file = File(receipt.imagePath);
        if (await file.exists()) {
          await file.delete();
        }
        await receiptDb.deleteReceipt(receiptId);
      }
    } catch (e) {
      debugPrint('Receipt cleanup failed for $receiptId: $e');
    }
  }

  Future<void> deleteTransaction(String id, {bool deleteReceipt = true}) async {
    final transactionIndex = _transactions.indexWhere((t) => t.id == id);
    final transaction = transactionIndex == -1
        ? await _dbHelper.getTransactionById(id)
        : _transactions[transactionIndex];

    if (transaction == null) return;

    if (transaction.isRecurring) {
      // Tombstone this month so checkAndGenerateRecurringTransactions never
      // resurrects the deleted instance on the next app start.
      final recurrenceId = transaction.recurrenceId ?? transaction.id;
      await _dbHelper.insertRecurringSkip(
        recurrenceId,
        transaction.date.year,
        transaction.date.month,
      );

      // The series itself continues: make sure next month's instance exists
      // even if this row was the series seed.
      final nextMonth = DateTime(
        transaction.date.year,
        transaction.date.month + 1,
        1,
      );
      await _generateRecurringInstance(
        transaction,
        nextMonth.year,
        nextMonth.month,
      );
    }

    if (await _dbHelper.deleteTransaction(id) == -1) {
      throw StateError('Could not delete transaction');
    }
    _transactions.removeWhere((t) => t.id == id);
    // A loan booking or repayment must not survive as a debt entry once the
    // money movement is gone (multi-select delete, AI delete, swipe).
    await DebtDBHelper().detachTransaction(id);

    // Clean up the attached receipt (row + image file) so deleting a
    // transaction never leaves an orphaned receipt behind.
    if (deleteReceipt && transaction.receiptId != null) {
      await _deleteReceipt(transaction.receiptId!);
    }

    DateTime startDate =
        DateTime(transaction.date.year, transaction.date.month, 1);
    DateTime endDate =
        DateTime(transaction.date.year, transaction.date.month + 1, 0);

    _updateTotalsForMonth(startDate, endDate);
    await _calculateCategoryAmounts(); // Await to avoid double-notify race
    await loadUpcomingTransactions(notify: false); // Refresh upcoming payments
    notifyListeners(); // Single notify after ALL data is ready
    await _notifyBalancesAffected();
    ActivityLogger().deleted(
      transaction.isTransfer
          ? ActivityEntity.transfer
          : ActivityEntity.transaction,
      transaction.title,
      amount: transaction.amount,
    );
    if (transaction.isRecurring) BillReminderScheduler().reschedule();
  }

  /// Every active recurring series — income *and* expense — one entry per
  /// series (the original template row), regardless of date.
  ///
  /// The "upcoming payments" views are expense-only and date-windowed, so a
  /// recurring income (or an item whose date already passed this month) never
  /// showed up there and could not be stopped. This backs the Recurring
  /// manager screen, which can stop any series.
  Future<List<Transaction>> getRecurringSeries() async {
    final series = await _dbHelper.getRecurringTransactions();
    series.sort((a, b) {
      // Income first, then by title, so the list is stable and scannable.
      if (a.isExpense != b.isExpense) return a.isExpense ? 1 : -1;
      return a.title.toLowerCase().compareTo(b.title.toLowerCase());
    });
    return series;
  }

  /// Stop a recurring payment by disabling its recurring flag and deleting all future instances
  Future<void> stopRecurringPayment(Transaction transaction) async {
    final recurrenceId = transaction.recurrenceId ?? transaction.id;
    await _dbHelper.deactivateRecurringSeries(transaction);

    // Update local state
    final now = DateTime.now();
    final tomorrow = DateTime(now.year, now.month, now.day + 1);
    _transactions.removeWhere((t) =>
        t.isRecurring &&
        (t.recurrenceId ?? t.id) == recurrenceId &&
        !t.date.isBefore(tomorrow));
    for (final item in _transactions) {
      if (item.isRecurring && (item.recurrenceId ?? item.id) == recurrenceId) {
        item.isRecurring = false;
        item.recurrenceId = null;
        item.modifiedOn = DateTime.now();
      }
    }

    // Refresh upcoming transactions
    await loadUpcomingTransactions(notify: false);

    notifyListeners();
    BillReminderScheduler().reschedule();
  }

  /// Whether [date] falls on any day from [start] to [end], both included,
  /// whatever its time of day.
  static bool _inDays(DateTime date, DateTime start, DateTime end) =>
      !date.isBefore(DateTime(start.year, start.month, start.day)) &&
      date.isBefore(DateTime(end.year, end.month, end.day + 1));

  void _updateTotalsForMonth(DateTime startDate, DateTime endDate) {
    _lastTotalsStart = startDate;
    _lastTotalsEnd = endDate;
    totalExpenses = _transactions
        .where((transaction) =>
            transaction.isExpense &&
            !transaction.excludedFromTotals &&
            _inDays(transaction.date, startDate, endDate))
        .fold(0.0, (sum, transaction) => sum + baseAmount(transaction));

    totalIncome = _transactions
        .where((transaction) =>
            !transaction.isExpense &&
            !transaction.excludedFromTotals &&
            _inDays(transaction.date, startDate, endDate))
        .fold(0.0, (sum, transaction) => sum + baseAmount(transaction));
  }

  // Returns Future<void> so callers can await it and avoid race conditions
  // where notifyListeners() fires before category data is computed.
  // The internal notifyListeners() call has been removed — callers manage that.
  Future<void> _calculateCategoryAmounts() async {
    Map<int, double> categoryTotals = {};

    // Calculate the total amount per category
    for (var transaction in _transactions) {
      if (transaction.isExpense && !transaction.excludedFromTotals) {
        final amt = baseAmount(transaction);
        if (categoryTotals.containsKey(transaction.categoryId)) {
          categoryTotals[transaction.categoryId] =
              categoryTotals[transaction.categoryId]! + amt;
        } else {
          categoryTotals[transaction.categoryId] = amt;
        }
      }
    }

    // Fetch all category details in one query instead of one per category —
    // the per-id loop ran N sequential DB queries on every save/load.
    final allCategories = await DBHelper().getAllCategories();
    final detailsById = {
      for (final row in allCategories) row['id'] as int: row,
    };

    List<CategoryAmount> categoryList = [];

    for (var entry in categoryTotals.entries) {
      int categoryId = entry.key;
      double amount = entry.value;
      final categoryDetails = detailsById[categoryId];

      if (categoryDetails != null) {
        categoryList.add(CategoryAmount(
          id: categoryId,
          name: categoryDetails['name'],
          icon: categoryDetails['icon'],
          color: models.Category.fromMap(categoryDetails).color,
          amount: amount,
        ));
      } else {
        // Handle unknown/deleted categories
        categoryList.add(CategoryAmount(
          id: categoryId,
          name: 'Unknown',
          icon: 'assets/categories/other.png',
          color: AppColors.categoryPalette.last,
          amount: amount,
        ));
      }
    }

    categoryList = distinctSliceColors(categoryList, chosenColorIds: {
      for (final row in allCategories)
        if (row['color'] != null) row['id'] as int,
    });

    // Update the categories list — caller will notify.
    categories = categoryList;
  }

  /// Unset colours come from id % palette, so categories 12 ids apart (Food
  /// and Subscriptions) share one and their slices blur together. Bigger
  /// slices keep theirs; a clashing colour the user never chose takes the
  /// first unused palette entry. Order of the list is preserved.
  static List<CategoryAmount> distinctSliceColors(
    List<CategoryAmount> slices, {
    required Set<int> chosenColorIds,
  }) {
    final used = <int>{};
    final recoloured = <int, Color>{};
    final bySize = [...slices]..sort((a, b) => b.amount.compareTo(a.amount));
    for (final c in bySize) {
      var color = c.color;
      if (!chosenColorIds.contains(c.id) && used.contains(color.toARGB32())) {
        color = AppColors.categoryPalette.firstWhere(
            (p) => !used.contains(p.toARGB32()),
            orElse: () => color);
        recoloured[c.id] = color;
      }
      used.add(color.toARGB32());
    }
    return [
      for (final c in slices)
        recoloured.containsKey(c.id)
            ? CategoryAmount(
                id: c.id,
                name: c.name,
                icon: c.icon,
                color: recoloured[c.id]!,
                amount: c.amount)
            : c,
    ];
  }

  List<Transaction> getTransactionsByCategory(int categoryId) {
    return _transactions
        .where((transaction) => transaction.categoryId == categoryId)
        .toList();
  }

  /// Get total spending for a specific category within a date range
  double getCategorySpending(
      int categoryId, DateTime startDate, DateTime endDate) {
    return _transactions
        .where((transaction) =>
            transaction.categoryId == categoryId &&
            transaction.isExpense &&
            !transaction.excludedFromTotals &&
            _inDays(transaction.date, startDate, endDate))
        .fold(0.0, (sum, transaction) => sum + baseAmount(transaction));
  }

  /// Returns whether any entry was added.
  Future<bool> checkAndGenerateRecurringTransactions() async {
    final recurringTransactions = await _dbHelper.getRecurringTransactions();
    if (recurringTransactions.isEmpty) return false;
    var added = false;

    final now = DateTime.now();
    final nextMonth = DateTime(now.year, now.month + 1, 1);

    // Prefetch which series already have an instance in each target month,
    // so we don't re-query the whole month once per recurring series.
    final existingCurrentMonth =
        await _recurrenceIdsForMonth(now.year, now.month);
    final existingNextMonth =
        await _recurrenceIdsForMonth(nextMonth.year, nextMonth.month);

    debugPrint(
        '🔄 checkAndGenerateRecurringTransactions: Found ${recurringTransactions.length} recurring transactions');

    for (var originalTransaction in recurringTransactions) {
      final isCurrentMonth = originalTransaction.date.year == now.year &&
          originalTransaction.date.month == now.month;
      final isPreviousMonth = originalTransaction.date.year < now.year ||
          (originalTransaction.date.year == now.year &&
              originalTransaction.date.month < now.month);

      if (isPreviousMonth) {
        // For previous month transactions: generate current + next month
        added |= await _generateRecurringInstance(
          originalTransaction,
          now.year,
          now.month,
          existingRecurrenceIds: existingCurrentMonth,
        );
        added |= await _generateRecurringInstance(
          originalTransaction,
          nextMonth.year,
          nextMonth.month,
          existingRecurrenceIds: existingNextMonth,
        );
      } else if (isCurrentMonth) {
        // For current month transactions: only generate next month
        // (current month instance already exists as the original)
        added |= await _generateRecurringInstance(
          originalTransaction,
          nextMonth.year,
          nextMonth.month,
          existingRecurrenceIds: existingNextMonth,
        );
      }
    }

    debugPrint('✅ checkAndGenerateRecurringTransactions: Completed');
    return added;
  }

  /// Recurrence ids that already have an instance in the given month.
  Future<Set<String>> _recurrenceIdsForMonth(int year, int month) async {
    final transactions = await _dbHelper.getTransactionsByType(
      startDate: DateTime(year, month, 1),
      endDate: DateTime(year, month + 1, 0),
    );
    return transactions
        .where((t) => t.isRecurring)
        .map((t) => t.recurrenceId ?? t.id)
        .toSet();
  }

  /// Helper method to generate a recurring transaction instance for a specific
  /// month. Inserts directly into the DB — callers are responsible for
  /// reloading state afterwards, so generating N instances doesn't trigger N
  /// full recomputes and UI rebuilds.
  Future<bool> _generateRecurringInstance(
    Transaction originalTransaction,
    int targetYear,
    int targetMonth, {
    Set<String>? existingRecurrenceIds,
  }) async {
    // Calculate the target day for the specified month
    // Handle edge cases like Feb 30th -> Feb 28th/29th
    int targetDay = originalTransaction.date.day;
    int lastDayOfMonth = DateTime(targetYear, targetMonth + 1, 0).day;
    int actualDay = targetDay > lastDayOfMonth ? lastDayOfMonth : targetDay;

    DateTime targetDate = DateTime(targetYear, targetMonth, actualDay,
        originalTransaction.date.hour, originalTransaction.date.minute);
    final recurrenceId =
        originalTransaction.recurrenceId ?? originalTransaction.id;

    // Check if this recurrence has already been processed for this month
    final existing = existingRecurrenceIds ??
        await _recurrenceIdsForMonth(targetYear, targetMonth);

    if (existing.contains(recurrenceId)) return false;

    // Never resurrect an instance the user deliberately deleted.
    if (await _dbHelper.isRecurringSkipped(
        recurrenceId, targetYear, targetMonth)) {
      return false;
    }
    existing.add(recurrenceId);

    // Clone and Create
    // Same id on every device, so phone and web generating this month's
    // instance offline sync into one row instead of a duplicate.
    Transaction newTransaction = Transaction.createNew(
      id: '$recurrenceId-$targetYear-$targetMonth',
      title: originalTransaction.title,
      amount: originalTransaction.amount,
      categoryId: originalTransaction.categoryId,
      accountId: originalTransaction.accountId,
      date: targetDate,
      isExpense: originalTransaction.isExpense,
      isRecurring: true,
      recurrenceId: recurrenceId,
    );

    await _dbHelper.insertTransaction(newTransaction);
    return true;
  }

  /// Previous month's expenses for comparison. The month in progress is
  /// compared with the same days, or its first weeks always look thrifty.
  Future<void> loadPreviousMonthExpenses(DateTime currentMonth,
      {bool notify = true}) async {
    final prevMonth = DateTime(
      currentMonth.month == 1 ? currentMonth.year - 1 : currentMonth.year,
      currentMonth.month == 1 ? 12 : currentMonth.month - 1,
      1,
    );

    final startDate = DateTime(prevMonth.year, prevMonth.month, 1);
    final now = DateTime.now();
    var endDate = DateTime(prevMonth.year, prevMonth.month + 1, 0);
    if (currentMonth.year == now.year &&
        currentMonth.month == now.month &&
        now.day < endDate.day) {
      endDate = DateTime(prevMonth.year, prevMonth.month, now.day);
    }

    final transactions = await _dbHelper.getTransactionsByType(
      startDate: startDate,
      endDate: endDate,
    );

    _previousMonthExpenses = transactions
        .where((t) => t.isExpense && !t.excludedFromTotals)
        .fold(0.0, (sum, t) => sum + baseAmount(t));

    if (notify) notifyListeners();
  }

  /// A period's expenses to date, counted the way [transactions] is, without
  /// replacing the shared list.
  Future<List<Transaction>> getExpensesForRange({
    required DateTime startDate,
    required DateTime endDate,
  }) async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day, 23, 59, 59);
    final rows = await _dbHelper.getTransactionsByType(
      isExpense: true,
      startDate: startDate,
      endDate: endDate,
    );
    return rows
        .where((t) => !t.excludedFromTotals && !t.date.isAfter(today))
        .toList();
  }

  /// Entries dated after today in the month last asked for. Kept apart from
  /// [transactions], whose totals only count what has happened.
  List<Transaction> _scheduled = [];
  DateTime? _scheduledMonth;

  Future<void> loadScheduledTransactions(DateTime month) async {
    final wanted = _scheduledMonth = DateTime(month.year, month.month);
    final now = DateTime.now();
    final tomorrow = DateTime(now.year, now.month, now.day + 1);
    final lastDay = DateTime(month.year, month.month + 1, 0);
    if (lastDay.isBefore(tomorrow)) {
      _scheduled = [];
      return;
    }
    final rows = await _dbHelper.getTransactionsByType(
      startDate: wanted.isAfter(tomorrow) ? wanted : tomorrow,
      endDate: lastDay,
    );
    if (_scheduledMonth != wanted) return; // moved on to another month
    _scheduled = rows;
    notifyListeners();
  }

  /// [transactions] plus the scheduled entries. One just added is in both.
  List<Transaction> get transactionsWithScheduled {
    final loaded = {for (final t in _transactions) t.id};
    return [
      ..._transactions,
      ..._scheduled.where((t) => !loaded.contains(t.id)),
    ];
  }

  /// Group transactions by day for calendar view, scheduled ones included
  Map<DateTime, List<Transaction>> getTransactionsByDay(DateTime month) {
    final startDate = DateTime(month.year, month.month, 1);
    final endDate = DateTime(month.year, month.month + 1, 0);

    Map<DateTime, List<Transaction>> grouped = {};

    for (var transaction in transactionsWithScheduled) {
      if (_inDays(transaction.date, startDate, endDate)) {
        final day = DateTime(
          transaction.date.year,
          transaction.date.month,
          transaction.date.day,
        );

        if (!grouped.containsKey(day)) {
          grouped[day] = [];
        }
        grouped[day]!.add(transaction);
      }
    }

    return grouped;
  }

  /// Twelve months starting at [startMonth] in [year], converted to the base
  /// currency and excluding transfers. January remains the default.
  Future<List<double>> monthlyExpenseTotals(int year,
      {int startMonth = 1}) async {
    final period = FinancialYear(year, startMonth: startMonth);
    final txns = await getExpensesForRange(
        startDate: period.start, endDate: period.end);
    final totals = List<double>.filled(12, 0.0);
    for (final t in txns) {
      totals[period.indexOf(t.date)] += baseAmount(t);
    }
    return totals;
  }

  /// Get total income for a specific day
  double getDayIncome(DateTime day) {
    return _transactions
        .where((t) =>
            !t.isExpense &&
            !t.excludedFromTotals &&
            t.date.year == day.year &&
            t.date.month == day.month &&
            t.date.day == day.day)
        .fold(0.0, (sum, t) => sum + baseAmount(t));
  }

  /// Get transactions for a specific day
  List<Transaction> getTransactionsForDay(DateTime day) {
    return transactionsWithScheduled
        .where((t) =>
            t.date.year == day.year &&
            t.date.month == day.month &&
            t.date.day == day.day)
        .toList();
  }
}
