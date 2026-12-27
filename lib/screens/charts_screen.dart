import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:provider/provider.dart';
import '../db/category_db_helper.dart';
import '../db/transaction_db_helper.dart';
import '../models/transaction.dart';
import '../models/account.dart';
import '../providers/transaction_provider.dart';
import '../widgets/charts/categories_pie_chart.dart';
import '../widgets/charts/accounts_pie_chart.dart';
import '../widgets/net_worth_trend_chart.dart';
import '../widgets/yearly_expenses_chart.dart';
import '../providers/account_provider.dart';
import '../providers/settings_provider.dart';
import '../utilities/constants.dart';
import '../utilities/functions.dart';
import '../utilities/responsive.dart';
import '../utilities/theme_helper.dart';
import 'package:intl/intl.dart';

class ChartsScreen extends StatefulWidget {
  final ValueListenable<int> activationSignal;

  const ChartsScreen({
    super.key,
    required this.activationSignal,
  });

  @override
  State<ChartsScreen> createState() => _ChartsScreenState();
}

class _ChartsScreenState extends State<ChartsScreen> {
  DateTime _selectedMonth = DateTime.now();
  bool _wasVisible = false;
  int _selectedChart = 0; // 0 for Expenses, 1 for Accounts
  int _categorySelectionResetToken = 0;
  List<Transaction> _previousMonthTransactions = [];
  Map<int, String> _categoryNames = {};

  @override
  void initState() {
    super.initState();
    widget.activationSignal.addListener(_handleActivation);
  }

  @override
  void dispose() {
    widget.activationSignal.removeListener(_handleActivation);
    super.dispose();
  }

  void _handleActivation() {
    if (!mounted) return;
    setState(() {
      _categorySelectionResetToken++;
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Reload each time the tab reappears: other screens, including the list a
    // slice opens, may have loaded other dates into the shared list.
    final visible = TickerMode.of(context);
    if (visible && !_wasVisible) _fetchData(context, _selectedMonth);
    _wasVisible = visible;
  }

  Future<void> _fetchData(BuildContext context, DateTime month) async {
    final transactionProvider =
        Provider.of<TransactionProvider>(context, listen: false);
    final accountProvider =
        Provider.of<AccountProvider>(context, listen: false);

    final startDate = DateTime(month.year, month.month, 1);
    final endDate = DateTime(month.year, month.month + 1, 0);

    await transactionProvider.loadTransactionsFromDB(
      startDate: startDate,
      endDate: endDate,
    );
    await accountProvider.loadAccounts();
    await _loadInsightData(month);
  }

  Future<void> _loadInsightData(DateTime month) async {
    final previousMonth = DateTime(month.year, month.month - 1, 1);
    final previousStart = DateTime(previousMonth.year, previousMonth.month, 1);
    final previousEnd =
        DateTime(previousMonth.year, previousMonth.month + 1, 0, 23, 59, 59);

    final previousTransactions =
        await TransactionDBHelper().getTransactionsByType(
      startDate: previousStart,
      endDate: previousEnd,
    );
    final categories = await DBHelper().getAllCategories();
    final categoryNames = {
      for (final category in categories)
        if (category['id'] != null)
          category['id'] as int: category['name'] as String,
    };

    // A slow load for a month since left must not land under the new one.
    if (!mounted || month != _selectedMonth) return;
    setState(() {
      _previousMonthTransactions = previousTransactions;
      _categoryNames = categoryNames;
    });
  }

  void _showMonthPicker(BuildContext context) {
    // Browsing years must not touch the screen's month: closing the picker
    // without choosing left the title on one year and the charts on another.
    var viewingYear = _selectedMonth.year;
    showDialog(
      context: context,
      builder: (BuildContext context) {
        return StatefulBuilder(
          builder: (context, setState) {
            final months = List.generate(12, (index) {
              return DateTime(viewingYear, index + 1);
            });

            return Dialog(
              backgroundColor: context.appSurface,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppDimensions.radiusMedium),
              ),
              child: Container(
                constraints: const BoxConstraints(maxWidth: 340),
                padding: const EdgeInsets.all(AppDimensions.spacing20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Header with Year Navigation
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'Select Month',
                          style: AppTextStyles.h3.copyWith(
                            fontWeight: FontWeight.bold,
                            color: context.textPrimary,
                          ),
                        ),
                        Row(
                          children: [
                            IconButton(
                              onPressed: () {
                                setState(() => viewingYear--);
                              },
                              icon: Icon(Icons.chevron_left,
                                  color: context.textSecondary),
                            ),
                            Text(
                              '$viewingYear',
                              style: AppTextStyles.bodyLarge.copyWith(
                                fontWeight: FontWeight.bold,
                                color: context.textPrimary,
                              ),
                            ),
                            IconButton(
                              onPressed: () {
                                setState(() => viewingYear++);
                              },
                              icon: Icon(Icons.chevron_right,
                                  color: context.textSecondary),
                            ),
                          ],
                        ),
                      ],
                    ),
                    const SizedBox(height: AppDimensions.spacing20),
                    // Month Grid
                    // Sizes to its 12 months instead of being clipped to a
                    // fixed height, which hid Jul-Dec entirely.
                    Flexible(
                      child: GridView.builder(
                        shrinkWrap: true,
                        physics: const ClampingScrollPhysics(),
                        gridDelegate:
                            const SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 3,
                          childAspectRatio: 1.6,
                          crossAxisSpacing: 12,
                          mainAxisSpacing: 12,
                        ),
                        itemCount: months.length,
                        itemBuilder: (context, index) {
                          final month = months[index];
                          final isSelected =
                              month.month == _selectedMonth.month &&
                                  month.year == _selectedMonth.year;

                          return InkWell(
                            onTap: () {
                              // Update the parent state and close dialog
                              this.setState(() {
                                _selectedMonth = month;
                                _previousMonthTransactions = [];
                                _categorySelectionResetToken++;
                              });
                              _fetchData(context, month);
                              Navigator.pop(context);
                            },
                            borderRadius: BorderRadius.circular(
                                AppDimensions.radiusMedium),
                            child: Container(
                              decoration: BoxDecoration(
                                color: isSelected
                                    ? context.appAccent
                                    : context.appBackground,
                                borderRadius: BorderRadius.circular(
                                    AppDimensions.radiusMedium),
                                border: isSelected
                                    ? null
                                    : Border.all(
                                        color: AppColors.divider,
                                        width: 1,
                                      ),
                              ),
                              child: Center(
                                child: Text(
                                  DateFormat('MMM').format(month),
                                  style: AppTextStyles.bodyMedium.copyWith(
                                    color: isSelected
                                        ? context.textPrimary
                                        : context.textSecondary,
                                    fontWeight: isSelected
                                        ? FontWeight.bold
                                        : FontWeight.normal,
                                  ),
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.appBackground,
      appBar: AppBar(
        backgroundColor: context.appBackground,
        elevation: 0,
        title: const Text('Charts'),
        actions: [
          // Month selector button
          Container(
            margin: const EdgeInsets.only(right: 16),
            child: TextButton.icon(
              onPressed: () => _showMonthPicker(context),
              icon: const Icon(Icons.calendar_month, size: 18),
              label: Text(
                '${DateFormat('MMM yyyy').format(_selectedMonth)} ▼',
                style: AppTextStyles.bodyMedium.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              style: TextButton.styleFrom(
                foregroundColor: context.appAccent,
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              ),
            ),
          ),
        ],
      ),
      body: Consumer3<TransactionProvider, AccountProvider, SettingsProvider>(
        builder:
            (context, transactionProvider, accountProvider, settings, child) {
          final transactions = transactionProvider.transactions;

          // Calculate totals — scoped to the selected month. The shared
          // transaction list may hold a wider range loaded by another tab, so
          // sum only this month to avoid a wrong headline total.
          final monthStart =
              DateTime(_selectedMonth.year, _selectedMonth.month, 1);
          final monthEnd =
              DateTime(_selectedMonth.year, _selectedMonth.month + 1, 1);
          double totalExpenses = 0.0;
          double totalIncome = 0.0;
          for (var transaction in transactions) {
            if (transaction.date.isBefore(monthStart) ||
                !transaction.date.isBefore(monthEnd)) {
              continue;
            }
            if (transaction.excludedFromTotals) continue;
            final amt = transactionProvider.baseAmount(transaction);
            if (transaction.isExpense) {
              totalExpenses += amt;
            } else {
              totalIncome += amt;
            }
          }

          return RefreshIndicator(
            onRefresh: () => _fetchData(context, _selectedMonth),
            color: context.appAccent,
            child: SingleChildScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              // Extra bottom room so the last card can scroll clear of the +.
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
              child: context.constrainedContent(
                Column(
                children: [
                  // Chart Selector
                  Container(
                    width: double.infinity,
                    margin:
                        const EdgeInsets.only(bottom: AppDimensions.spacing20),
                    padding: const EdgeInsets.all(4),
                    decoration: BoxDecoration(
                      color: context.appSurfaceLight,
                      borderRadius:
                          BorderRadius.circular(AppDimensions.radiusMedium),
                      border: Border.all(
                        color: AppColors.divider.withValues(alpha: 0.5),
                        width: 1,
                      ),
                    ),
                    child: Row(
                      children: [
                        _buildTypeSelector(0, 'Expenses'),
                        _buildTypeSelector(1, 'Accounts'),
                      ],
                    ),
                  ),

                  _selectedChart == 0
                      ? _buildMonthlyInsightsCard(
                          context,
                          transactions: transactions,
                          previousTransactions: _previousMonthTransactions,
                          totalIncome: totalIncome,
                          totalExpenses: totalExpenses,
                          currencySymbol: settings.currencySymbol,
                          currencyCode: settings.currencyCode,
                        )
                      : _buildAccountInsightsCard(
                          context,
                          transactions: transactions,
                          accounts: accountProvider.accounts,
                          netWorth: accountProvider.netWorth,
                          totalExpenses: totalExpenses,
                          currencySymbol: settings.currencySymbol,
                          currencyCode: settings.currencyCode,
                        ),
                  const SizedBox(height: AppDimensions.spacing20),

                  // Chart Card
                  Container(
                    padding: const EdgeInsets.all(AppDimensions.spacing20),
                    decoration: BoxDecoration(
                      color: context.appSurfaceLight,
                      borderRadius:
                          BorderRadius.circular(AppDimensions.radiusLarge),
                      border: Border.all(
                        color: context.appAccent.withValues(alpha: 0.2),
                        width: 1,
                      ),
                    ),
                    child: _selectedChart == 0
                        ? CategoriesPieChart(
                            screenHeight:
                                MediaQuery.of(context).size.height * 0.8,
                            categories: transactionProvider.categories,
                            currentMonth: _selectedMonth,
                            previousAmounts:
                                _expensesByCategory(_previousMonthTransactions),
                            resetSelectionToken: _categorySelectionResetToken,
                          )
                        : AccountsPieChart(
                            currentMonth: _selectedMonth,
                          ),
                  ),

                  // Yearly expenses — Expenses tab only.
                  if (_selectedChart == 0) ...[
                    const SizedBox(height: AppDimensions.spacing20),
                    YearlyExpensesChart(
                      year: _selectedMonth.year,
                      highlightMonth: _selectedMonth.month,
                      startMonth: context.watch<SettingsProvider>()
                          .regionalPreferences.financialYearStartMonth,
                      // Tapping "View" on a bar jumps the whole Charts
                      // screen to that month (same path as the month picker).
                      onViewMonth: (month) {
                        setState(() {
                          _selectedMonth = month;
                          _previousMonthTransactions = [];
                          _categorySelectionResetToken++;
                        });
                        _fetchData(context, month);
                      },
                    ),
                  ],

                  // Net worth over time — Accounts tab only.
                  if (_selectedChart == 1) ...[
                    const SizedBox(height: AppDimensions.spacing20),
                    // Keyed so it reloads when a balance changes.
                    NetWorthTrendChart(key: ValueKey(accountProvider.netWorth)),
                  ],
                ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildTypeSelector(int index, String text) {
    final isSelected = _selectedChart == index;
    return Expanded(
      child: GestureDetector(
        onTap: () {
          setState(() {
            _selectedChart = index;
          });
        },
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(
            color: isSelected ? context.appAccent : Colors.transparent,
            borderRadius: BorderRadius.circular(AppDimensions.radiusSmall),
          ),
          alignment: Alignment.center,
          child: Text(
            text,
            style: AppTextStyles.bodyMedium.copyWith(
              color: isSelected
                  ? Theme.of(context).colorScheme.onPrimary
                  : context.textSecondary,
              fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildMonthlyInsightsCard(
    BuildContext context, {
    required List<Transaction> transactions,
    required List<Transaction> previousTransactions,
    required double totalIncome,
    required double totalExpenses,
    required String currencySymbol,
    required String currencyCode,
  }) {
    final previousExpenses = _sumByType(previousTransactions, isExpense: true);
    final previousIncome = _sumByType(previousTransactions, isExpense: false);
    final expenseDelta = totalExpenses - previousExpenses;
    final incomeDelta = totalIncome - previousIncome;
    final expensePercent = _percentChange(totalExpenses, previousExpenses);
    final topCategory = _topExpenseCategory(transactions);
    final previousTopCategory = _topExpenseCategory(previousTransactions);
    final netSavings = totalIncome - totalExpenses;
    final now = DateTime.now();
    final isCurrentMonth =
        _selectedMonth.year == now.year && _selectedMonth.month == now.month;
    // Early in a month nearly everything looks "down", so say what it is
    // being compared with.
    final previousName = DateFormat('MMM')
        .format(DateTime(_selectedMonth.year, _selectedMonth.month - 1));
    final versus =
        isCurrentMonth ? 'vs all of $previousName' : 'vs $previousName';
    final trendColor =
        expenseDelta <= 0 ? AppColors.positive : AppColors.negative;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(AppDimensions.spacing16),
      decoration: BoxDecoration(
        color: context.appSurfaceLight,
        borderRadius: BorderRadius.circular(AppDimensions.radiusLarge),
        border: Border.all(
          color: context.appAccent.withValues(alpha: 0.2),
          width: 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: context.appAccent.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  Icons.query_stats,
                  color: context.appAccent,
                  size: 22,
                ),
              ),
              const SizedBox(width: AppDimensions.spacing12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Monthly Insights',
                      style: AppTextStyles.bodyLarge.copyWith(
                        color: context.textPrimary,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      _insightSummary(
                        hasPrevious: previousExpenses > 0,
                        expenseDelta: expenseDelta,
                        expensePercent: expensePercent,
                        topCategory: topCategory.name,
                        versus: versus,
                        hasExpenses: totalExpenses > 0,
                      ),
                      style: AppTextStyles.bodySmall.copyWith(
                        color: context.textSecondary,
                        letterSpacing: 0,
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: AppDimensions.spacing16),
          Row(
            children: [
              Expanded(
                child: _buildInsightMetric(
                  context,
                  label: 'Expense trend',
                  // With no previous month there is no trend, only a total.
                  value: previousExpenses > 0
                      ? _formatSignedMoney(
                          expenseDelta, currencySymbol, currencyCode)
                      : UtilityFunction.formatMoney(totalExpenses,
                          symbol: currencySymbol, currencyCode: currencyCode),
                  detail: previousExpenses > 0
                      ? '${expensePercent.abs().toStringAsFixed(0)}% $versus'
                      : 'No previous data',
                  color: previousExpenses > 0
                      ? trendColor
                      : context.textPrimary,
                ),
              ),
              const SizedBox(width: AppDimensions.spacing12),
              Expanded(
                child: _buildInsightMetric(
                  context,
                  label: 'Net this month',
                  value: _formatSignedMoney(
                      netSavings, currencySymbol, currencyCode),
                  detail: netSavings >= 0 ? 'saved' : 'deficit',
                  color:
                      netSavings >= 0 ? AppColors.positive : AppColors.negative,
                ),
              ),
            ],
          ),
          const SizedBox(height: AppDimensions.spacing12),
          Row(
            children: [
              Expanded(
                child: _buildInsightMetric(
                  context,
                  label: 'Top category',
                  value: topCategory.name,
                  detail: topCategory.amount > 0
                      ? UtilityFunction.formatMoney(
                          topCategory.amount,
                          symbol: currencySymbol,
                          currencyCode: currencyCode,
                        )
                      : 'No expenses',
                  color: context.textPrimary,
                ),
              ),
              const SizedBox(width: AppDimensions.spacing12),
              Expanded(
                child: _buildInsightMetric(
                  context,
                  label: 'Income change',
                  value: previousIncome > 0
                      ? _formatSignedMoney(
                          incomeDelta, currencySymbol, currencyCode)
                      : UtilityFunction.formatMoney(totalIncome,
                          symbol: currencySymbol, currencyCode: currencyCode),
                  detail: previousIncome > 0 ? versus : 'No previous data',
                  color: previousIncome <= 0
                      ? context.textPrimary
                      : incomeDelta >= 0
                          ? AppColors.positive
                          : AppColors.warning,
                ),
              ),
            ],
          ),
          if (previousTopCategory.amount > 0 && topCategory.amount > 0) ...[
            const SizedBox(height: AppDimensions.spacing12),
            Text(
              topCategory.name == previousTopCategory.name
                  ? '${topCategory.name} is still your largest spending category.'
                  : 'Top category changed from ${previousTopCategory.name} to ${topCategory.name}.',
              style: AppTextStyles.caption.copyWith(
                color: context.textSecondary,
                fontSize: 10,
                letterSpacing: 0,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ],
      ),
    );
  }

  /// Account-focused summary shown on the "Accounts" tab (mirrors the layout
  /// of the expense insights card, but every metric is about accounts).
  Widget _buildAccountInsightsCard(
    BuildContext context, {
    required List<Transaction> transactions,
    required List<Account> accounts,
    required double netWorth,
    required double totalExpenses,
    required String currencySymbol,
    required String currencyCode,
  }) {
    // Spending per account this month.
    final txProvider = context.read<TransactionProvider>();
    final Map<int, double> spendByAccount = {};
    for (final t in transactions) {
      if (t.isExpense && !t.excludedFromTotals) {
        spendByAccount[t.accountId] =
            (spendByAccount[t.accountId] ?? 0.0) + txProvider.baseAmount(t);
      }
    }

    Account? topAccount;
    double topSpend = 0.0;
    for (final a in accounts) {
      final spent = spendByAccount[a.id] ?? 0.0;
      if (spent > topSpend) {
        topSpend = spent;
        topAccount = a;
      }
    }

    final accountCount = accounts.length;
    final avgPerAccount = accountCount > 0 ? totalExpenses / accountCount : 0.0;

    String money(double v) => UtilityFunction.formatMoney(
          v,
          symbol: currencySymbol,
          currencyCode: currencyCode,
        );

    final summary = accountCount == 0
        ? 'No accounts yet — add one to track balances.'
        : topAccount != null
            ? '$accountCount account${accountCount == 1 ? '' : 's'}. ${topAccount.name} spent the most this month.'
            : '$accountCount account${accountCount == 1 ? '' : 's'}. No spending this month.';

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(AppDimensions.spacing16),
      decoration: BoxDecoration(
        color: context.appSurfaceLight,
        borderRadius: BorderRadius.circular(AppDimensions.radiusLarge),
        border: Border.all(
          color: context.appAccent.withValues(alpha: 0.2),
          width: 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: context.appAccent.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  Icons.account_balance_wallet,
                  color: context.appAccent,
                  size: 22,
                ),
              ),
              const SizedBox(width: AppDimensions.spacing12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Account Insights',
                      style: AppTextStyles.bodyLarge.copyWith(
                        color: context.textPrimary,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      summary,
                      style: AppTextStyles.bodySmall.copyWith(
                        color: context.textSecondary,
                        letterSpacing: 0,
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: AppDimensions.spacing16),
          Row(
            children: [
              Expanded(
                child: _buildInsightMetric(
                  context,
                  label: 'Net worth',
                  value: money(netWorth),
                  detail: 'assets − liabilities',
                  color: netWorth >= 0
                      ? AppColors.positive
                      : AppColors.negative,
                ),
              ),
              const SizedBox(width: AppDimensions.spacing12),
              Expanded(
                child: _buildInsightMetric(
                  context,
                  label: 'Accounts',
                  value: '$accountCount',
                  detail: accountCount == 1 ? 'account' : 'accounts',
                  color: AppColors.accentBlue,
                ),
              ),
            ],
          ),
          const SizedBox(height: AppDimensions.spacing12),
          Row(
            children: [
              Expanded(
                child: _buildInsightMetric(
                  context,
                  label: 'Top account',
                  value: topAccount?.name ?? '—',
                  detail: topAccount != null ? money(topSpend) : 'No spending',
                  color: AppColors.accentPurple,
                ),
              ),
              const SizedBox(width: AppDimensions.spacing12),
              Expanded(
                child: _buildInsightMetric(
                  context,
                  label: 'Avg per account',
                  value: money(avgPerAccount),
                  detail: 'spent this month',
                  color: AppColors.warning,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildInsightMetric(
    BuildContext context, {
    required String label,
    required String value,
    required String detail,
    required Color color,
  }) {
    return Container(
      padding: const EdgeInsets.all(AppDimensions.spacing12),
      decoration: BoxDecoration(
        // Neutral like other inner boxes; the value text carries the colour.
        color: context.textPrimary.withValues(alpha: 0.05),
        borderRadius: BorderRadius.circular(AppDimensions.radiusSmall),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: AppTextStyles.caption.copyWith(
              color: context.textSecondary,
              fontSize: 10,
              fontWeight: FontWeight.w600,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: 5),
          // The tile's hero number — scale down to fit rather than truncate.
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              value,
              style: AppTextStyles.h3.copyWith(
                color: color,
                fontWeight: FontWeight.w800,
                fontSize: 18,
                letterSpacing: 0,
              ),
              maxLines: 1,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            detail,
            style: AppTextStyles.caption.copyWith(
              color: context.textSecondary,
              fontSize: 11,
              letterSpacing: 0,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }

  double _sumByType(List<Transaction> transactions, {required bool isExpense}) {
    final provider = context.read<TransactionProvider>();
    return transactions
        .where((transaction) =>
            transaction.isExpense == isExpense &&
            !transaction.excludedFromTotals)
        .fold(0.0, (sum, transaction) => sum + provider.baseAmount(transaction));
  }

  double _percentChange(double current, double previous) {
    if (previous <= 0) return current > 0 ? 100 : 0;
    return ((current - previous) / previous) * 100;
  }

  Map<int, double> _expensesByCategory(List<Transaction> transactions) {
    final provider = context.read<TransactionProvider>();
    final totals = <int, double>{};
    for (final transaction in transactions) {
      if (!transaction.isExpense || transaction.excludedFromTotals) continue;
      totals[transaction.categoryId] =
          (totals[transaction.categoryId] ?? 0) + provider.baseAmount(transaction);
    }
    return totals;
  }

  _CategoryInsight _topExpenseCategory(List<Transaction> transactions) {
    final totals = _expensesByCategory(transactions);
    if (totals.isEmpty) {
      return const _CategoryInsight(name: 'None', amount: 0);
    }

    final top = totals.entries.reduce((a, b) => a.value >= b.value ? a : b);
    return _CategoryInsight(
      name: _categoryNames[top.key] ?? 'Unknown',
      amount: top.value,
    );
  }

  String _formatSignedMoney(
    double value,
    String currencySymbol,
    String currencyCode,
  ) {
    final sign = value > 0
        ? '+'
        : value < 0
            ? '-'
            : '';
    return '$sign${UtilityFunction.formatMoney(
      value.abs(),
      symbol: currencySymbol,
      currencyCode: currencyCode,
    )}';
  }

  String _insightSummary({
    required bool hasPrevious,
    required double expenseDelta,
    required double expensePercent,
    required String topCategory,
    required String versus,
    required bool hasExpenses,
  }) {
    if (!hasExpenses) return 'No spending in this month.';
    final leader = '$topCategory is the biggest category.';
    if (!hasPrevious) return leader;
    if (expenseDelta == 0) return 'Spending is unchanged $versus. $leader';
    final direction = expenseDelta > 0 ? 'up' : 'down';
    return 'Spending is $direction ${expensePercent.abs().toStringAsFixed(0)}% $versus. $leader';
  }
}

class _CategoryInsight {
  final String name;
  final double amount;

  const _CategoryInsight({
    required this.name,
    required this.amount,
  });
}
