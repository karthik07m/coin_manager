import 'dart:math' show pow;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:table_calendar/table_calendar.dart';
import 'package:intl/intl.dart';
import '../providers/transaction_provider.dart';
import '../providers/settings_provider.dart';
import '../providers/category_provider.dart';
import '../utilities/constants.dart';
import '../utilities/theme_helper.dart';
import '../utilities/functions.dart';
import '../widgets/transaction_item.dart';
import 'transaction_form.dart';
import '../utilities/responsive.dart';

/// Years the calendar covers. Home's month picker stops at the same ones,
/// because TableCalendar breaks when opened outside its range.
const firstCalendarYear = 2000;
const lastCalendarYear = 2100;

class CalendarExpenseScreen extends StatefulWidget {
  final DateTime selectedMonth;

  const CalendarExpenseScreen({
    super.key,
    required this.selectedMonth,
  });

  @override
  State<CalendarExpenseScreen> createState() => _CalendarExpenseScreenState();
}

class _CalendarExpenseScreenState extends State<CalendarExpenseScreen>
    with TickerProviderStateMixin {
  late DateTime _focusedDay;
  bool _wasVisible = true; // initState does the first load
  late AnimationController _animationController;
  late Animation<double> _fadeAnimation;

  @override
  void initState() {
    super.initState();
    _focusedDay = widget.selectedMonth;

    _animationController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 300),
    );

    _fadeAnimation = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(
        parent: _animationController,
        curve: Curves.easeInOut,
      ),
    );

    _animationController.forward();

    // Load transactions for initial month
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _loadMonthData(_focusedDay);
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Editing an entry opens a full page over this one; pick up the change.
    final visible = TickerMode.of(context);
    if (visible && !_wasVisible) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _loadMonthData(_focusedDay);
      });
    }
    _wasVisible = visible;
  }

  void _loadMonthData(DateTime month) {
    final transactionProvider =
        Provider.of<TransactionProvider>(context, listen: false);

    final startDate = DateTime(month.year, month.month, 1);
    final endDate = DateTime(month.year, month.month + 1, 0);

    transactionProvider.loadTransactionsFromDB(
      startDate: startDate,
      endDate: endDate,
    );
    transactionProvider.loadScheduledTransactions(month);
  }

  @override
  void dispose() {
    _animationController.dispose();
    super.dispose();
  }

  Color _getExpenseColor(
      double amount, double maxAmount, BuildContext context) {
    if (amount == 0) return Colors.transparent;

    // Curved, not linear: next to one rent-sized day, $10 and $200 would
    // otherwise be the same pale tint.
    final intensity = pow((amount / maxAmount).clamp(0.0, 1.0), 0.4).toDouble();

    return Color.lerp(
      AppColors.negative.withValues(alpha: 0.12),
      AppColors.negative,
      intensity,
    )!;
  }

  /// Compact day-cell amount in the selected currency's notation
  /// (lakh/crore for INR, k/M otherwise). No symbol — the cell is tiny.
  String _formatAmount(double amount) {
    return UtilityFunction.formatCompactMoney(amount, symbol: '');
  }

  void _showDayDetails(DateTime day) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => _DayDetailsSheet(day: day),
    );
  }

  /// The middle spending day, which one rent payment can't drag upwards.
  static double _typicalDay(Iterable<double> days) {
    final sorted = days.toList()..sort();
    final middle = sorted.length ~/ 2;
    return sorted.length.isOdd
        ? sorted[middle]
        : (sorted[middle - 1] + sorted[middle]) / 2;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.appBackground,
      appBar: AppBar(
        backgroundColor: context.appSurface,
        elevation: 0,
        leading: IconButton(
          icon: Icon(Icons.arrow_back, color: context.textPrimary),
          onPressed: () => Navigator.pop(context),
        ),
        title: Text(
          'Expense Calendar',
          style: AppTextStyles.h3.copyWith(
            color: context.textPrimary,
            fontWeight: FontWeight.bold,
          ),
        ),
      ),
      body: context.constrainedContent(Consumer<TransactionProvider>(
        builder: (context, transactionProvider, child) {
          final transactionsByDay =
              transactionProvider.getTransactionsByDay(_focusedDay);

          final isFuture = UtilityFunction.isFutureMonth(_focusedDay);
          final now = DateTime.now();
          final tomorrow = DateTime(now.year, now.month, now.day + 1);

          // Scheduled entries show on their day, but only count in a month
          // that hasn't started; otherwise the totals match Home's.
          final expensesByDay = <DateTime, double>{};
          double totalIncome = 0;
          double totalExpenses = 0;
          transactionsByDay.forEach((day, transactions) {
            final counts = isFuture || day.isBefore(tomorrow);
            for (final t in transactions) {
              if (t.excludedFromTotals) continue;
              final amount = transactionProvider.baseAmount(t);
              if (t.isExpense) {
                expensesByDay[day] = (expensesByDay[day] ?? 0) + amount;
                if (counts) totalExpenses += amount;
              } else if (counts) {
                totalIncome += amount;
              }
            }
          });
          final spent = Map.of(expensesByDay)
            ..removeWhere((day, _) => !isFuture && !day.isBefore(tomorrow));
          DateTime? highestDay;
          for (final MapEntry(key: day, value: amount) in spent.entries) {
            if (highestDay == null || amount > spent[highestDay]!) {
              highestDay = day;
            }
          }
          final maxExpense = highestDay == null ? 0.0 : spent[highestDay]!;
          final overspent = totalExpenses - totalIncome >= 0.005;

          final currencySymbol =
              Provider.of<SettingsProvider>(context, listen: false)
                  .currencySymbol;
          String money(double amount) => UtilityFunction.addCommaWithSign(amount,
              currencySymbol: currencySymbol);

          return FadeTransition(
            opacity: _fadeAnimation,
            child: SingleChildScrollView(
              physics: const BouncingScrollPhysics(),
              child: Column(
                children: [
                  // Calendar
                  Container(
                    margin: const EdgeInsets.all(AppDimensions.spacing16),
                    decoration: BoxDecoration(
                      color: context.appSurfaceLight,
                      borderRadius:
                          BorderRadius.circular(AppDimensions.radiusLarge),
                      border: Border.all(
                        color: context.appAccent.withValues(alpha: 0.2),
                        width: 1,
                      ),
                    ),
                    child: TableCalendar(
                      firstDay: DateTime(firstCalendarYear),
                      lastDay: DateTime(lastCalendarYear, 12, 31),
                      focusedDay: _focusedDay,
                      calendarFormat: CalendarFormat.month,
                      rowHeight: 64,
                      startingDayOfWeek: StartingDayOfWeek.sunday,
                      headerStyle: HeaderStyle(
                        formatButtonVisible: false,
                        titleCentered: true,
                        titleTextStyle: AppTextStyles.h3.copyWith(
                          color: context.textPrimary,
                          fontWeight: FontWeight.bold,
                        ),
                        leftChevronIcon: Icon(
                          Icons.chevron_left,
                          color: context.appAccent,
                        ),
                        rightChevronIcon: Icon(
                          Icons.chevron_right,
                          color: context.appAccent,
                        ),
                      ),
                      daysOfWeekStyle: DaysOfWeekStyle(
                        weekdayStyle: AppTextStyles.caption.copyWith(
                          color: context.textSecondary,
                          fontWeight: FontWeight.w600,
                        ),
                        weekendStyle: AppTextStyles.caption.copyWith(
                          color: context.textSecondary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      calendarStyle: CalendarStyle(
                        defaultTextStyle: AppTextStyles.bodyMedium.copyWith(
                          color: context.textPrimary,
                        ),
                        weekendTextStyle: AppTextStyles.bodyMedium.copyWith(
                          color: context.textPrimary,
                        ),
                        outsideTextStyle: AppTextStyles.bodyMedium.copyWith(
                          color: context.textSecondary.withValues(alpha: 0.5),
                        ),
                      ),
                      calendarBuilders: CalendarBuilders(
                        prioritizedBuilder: (context, day, focusedDay) {
                          // Days of the months either side keep the plain
                          // greyed style, today included.
                          if (day.month != focusedDay.month) {
                            return Center(
                              child: Text(
                                '${day.day}',
                                style: AppTextStyles.bodyMedium.copyWith(
                                  color: context.textSecondary
                                      .withValues(alpha: 0.5),
                                ),
                              ),
                            );
                          }
                          final key = DateTime(day.year, day.month, day.day);
                          final expense = expensesByDay[key] ?? 0;
                          return _buildDayCell(
                            day,
                            expense,
                            // Scheduled days stay unfilled: not spent yet.
                            key.isBefore(tomorrow)
                                ? _getExpenseColor(expense, maxExpense, context)
                                : null,
                            isSameDay(day, now),
                            transactionsByDay.containsKey(key),
                            currencySymbol,
                          );
                        },
                      ),
                      onDaySelected: (day, _) {
                        if (day.month == _focusedDay.month) {
                          _showDayDetails(day);
                          return;
                        }
                        // A greyed day: go to its month.
                        setState(() {
                          _focusedDay = DateTime(day.year, day.month);
                        });
                        _loadMonthData(_focusedDay);
                      },
                      onPageChanged: (focusedDay) {
                        setState(() {
                          _focusedDay = focusedDay;
                        });
                        // Load transactions for new month
                        _loadMonthData(focusedDay);
                      },
                    ),
                  ),

                  // Summary Card
                  Container(
                    margin: const EdgeInsets.symmetric(
                      horizontal: AppDimensions.spacing16,
                    ),
                    padding: const EdgeInsets.all(AppDimensions.spacing16),
                    decoration: BoxDecoration(
                      color: context.appSurfaceLight,
                      borderRadius:
                          BorderRadius.circular(AppDimensions.radiusLarge),
                      border: Border.all(
                        color: context.appAccent.withValues(alpha: 0.2),
                        width: 1,
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          isFuture ? 'Scheduled so far' : 'Monthly Summary',
                          style: AppTextStyles.h3.copyWith(
                            color: context.textPrimary,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: AppDimensions.spacing16),
                        if (totalIncome == 0 && totalExpenses == 0)
                          Text(
                            isFuture
                                ? 'Nothing scheduled yet'
                                : 'Nothing recorded this month',
                            style: AppTextStyles.bodyMedium
                                .copyWith(color: context.textSecondary),
                          )
                        else ...[
                          _buildSummaryRow(context, 'Income',
                              money(totalIncome), Icons.south_west_rounded,
                              AppColors.positive),
                          const SizedBox(height: AppDimensions.spacing12),
                          _buildSummaryRow(context, 'Expenses',
                              money(totalExpenses), Icons.north_east_rounded,
                              AppColors.negative),
                          const SizedBox(height: AppDimensions.spacing12),
                          _buildSummaryRow(
                              context,
                              isFuture
                                  ? (overspent
                                      ? 'Expected shortfall'
                                      : 'Expected left')
                                  : (overspent ? 'Overspent' : 'Left'),
                              money((totalIncome - totalExpenses).abs()),
                              Icons.account_balance_wallet_outlined,
                              overspent
                                  ? AppColors.negative
                                  : context.textPrimary),
                        ],
                        if (highestDay != null) ...[
                          const Divider(height: AppDimensions.spacing32),
                          _buildSummaryRow(
                              context,
                              'Biggest day (${DateFormat('MMM d').format(highestDay)})',
                              money(maxExpense),
                              Icons.arrow_upward,
                              context.textPrimary),
                          const SizedBox(height: AppDimensions.spacing12),
                          _buildSummaryRow(
                              context,
                              'Typical spending day',
                              money(_typicalDay(spent.values)),
                              Icons.calendar_today,
                              context.textPrimary),
                        ],
                      ],
                    ),
                  ),

                  const SizedBox(height: AppDimensions.spacing32),
                ],
              ),
            ),
          );
        },
      )),
    );
  }

  Widget _buildDayCell(
    DateTime day,
    double expense,
    Color? backgroundColor,
    bool isToday,
    bool hasTransactions,
    String currencySymbol,
  ) {
    // Whichever of black and white reads better on this tint.
    final Color textColor;
    if (expense > 0 && backgroundColor != null) {
      final cell = Color.alphaBlend(backgroundColor, context.appSurfaceLight);
      textColor = cell.computeLuminance() > 0.179 ? Colors.black : Colors.white;
    } else {
      textColor = context.textPrimary;
    }

    return Container(
      margin: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(AppDimensions.radiusSmall),
        border: isToday
            ? Border.all(
                color: context.appAccent,
                width: 2,
              )
            : null,
      ),
      child: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(
              '${day.day}',
              style: AppTextStyles.bodyMedium.copyWith(
                color: textColor,
                fontWeight:
                    isToday ? FontWeight.bold : FontWeight.normal,
                fontSize: 14,
              ),
            ),
            if (expense > 0)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 1.0),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    '$currencySymbol${_formatAmount(expense)}',
                    style: TextStyle(
                      color: textColor,
                      fontSize: 10,
                      fontWeight: FontWeight.bold,
                    ),
                    maxLines: 1,
                    textAlign: TextAlign.center,
                  ),
                ),
              )
            else if (hasTransactions)
              Container(
                margin: const EdgeInsets.only(top: 2),
                width: 4,
                height: 4,
                decoration: BoxDecoration(
                  color: context.appAccent,
                  shape: BoxShape.circle,
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildSummaryRow(
    BuildContext context,
    String label,
    String value,
    IconData icon,
    Color color,
  ) {
    return Row(
      children: [
        Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.15),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Icon(
            icon,
            size: 20,
            color: color,
          ),
        ),
        const SizedBox(width: AppDimensions.spacing12),
        Expanded(
          child: Text(
            label,
            style: AppTextStyles.bodyMedium.copyWith(
              color: context.textSecondary,
            ),
          ),
        ),
        Text(
          value,
          style: AppTextStyles.bodyLarge.copyWith(
            color: color,
            fontWeight: FontWeight.bold,
          ),
        ),
      ],
    );
  }
}

// Day Details Bottom Sheet
class _DayDetailsSheet extends StatelessWidget {
  final DateTime day;

  const _DayDetailsSheet({required this.day});

  @override
  Widget build(BuildContext context) {
    final categoryProvider = Provider.of<CategoryProvider>(context);
    final settingsProvider = Provider.of<SettingsProvider>(context);
    // Watched, so an entry edited from here is up to date on the way back.
    final txProvider = context.watch<TransactionProvider>();
    final transactions = txProvider.getTransactionsForDay(day);

    final totalExpenses = transactions
        .where((t) => t.isExpense && !t.excludedFromTotals)
        .fold(0.0, (sum, t) => sum + txProvider.baseAmount(t));
    final totalIncome = transactions
        .where((t) => !t.isExpense && !t.excludedFromTotals)
        .fold(0.0, (sum, t) => sum + txProvider.baseAmount(t));

    return DraggableScrollableSheet(
      initialChildSize: 0.6,
      minChildSize: 0.4,
      maxChildSize: 0.9,
      builder: (context, scrollController) {
        return Container(
          decoration: BoxDecoration(
            color: context.appSurface,
            borderRadius: const BorderRadius.vertical(
              top: Radius.circular(AppDimensions.radiusLarge),
            ),
          ),
          child: Column(
            children: [
              // Handle
              Container(
                margin: const EdgeInsets.only(top: 12),
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: context.textSecondary.withValues(alpha: 0.3),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),

              // Header
              Padding(
                padding: const EdgeInsets.all(AppDimensions.spacing20),
                child: Column(
                  children: [
                    Text(
                      DateFormat('EEEE, MMMM d, y').format(day),
                      style: AppTextStyles.h3.copyWith(
                        color: context.textPrimary,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: AppDimensions.spacing12),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                      children: [
                        _buildTotalChip(
                          context,
                          'Expenses',
                          totalExpenses,
                          AppColors.negative,
                          settingsProvider.currencySymbol,
                        ),
                        _buildTotalChip(
                          context,
                          'Income',
                          totalIncome,
                          AppColors.positive,
                          settingsProvider.currencySymbol,
                        ),
                      ],
                    ),
                  ],
                ),
              ),

              const Divider(height: 1),

              // Transactions List
              Expanded(
                child: transactions.isEmpty
                    ? ListView(
                        controller: scrollController,
                        padding: const EdgeInsets.all(AppDimensions.spacing32),
                        children: [
                          Text(
                            day.isAfter(DateTime.now())
                                ? 'Nothing scheduled for this day'
                                : 'Nothing recorded on this day',
                            textAlign: TextAlign.center,
                            style: AppTextStyles.bodyMedium
                                .copyWith(color: context.textSecondary),
                          ),
                          const SizedBox(height: AppDimensions.spacing12),
                          Center(
                            child: TextButton.icon(
                              onPressed: () => Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (_) => TransactionForm(date: day),
                                ),
                              ),
                              icon: const Icon(Icons.add_rounded),
                              label: const Text('Add transaction'),
                            ),
                          ),
                        ],
                      )
                    : ListView.builder(
                        controller: scrollController,
                        padding: const EdgeInsets.all(AppDimensions.spacing16),
                        itemCount: transactions.length,
                        itemBuilder: (context, index) {
                          final transaction = transactions[index];
                          return TransactionItem(
                            transaction,
                            categoryProvider
                                .categoryMap[transaction.categoryId],
                            key: ValueKey(transaction.id),
                          );
                        },
                      ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildTotalChip(
    BuildContext context,
    String label,
    double amount,
    Color color,
    String currencySymbol,
  ) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: 16,
        vertical: 8,
      ),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        children: [
          Text(
            label,
            style: AppTextStyles.caption.copyWith(
              color: context.textSecondary,
              fontSize: 11,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            UtilityFunction.addCommaWithSign(
              amount,
              currencySymbol: currencySymbol,
            ),
            style: AppTextStyles.bodyLarge.copyWith(
              color: color,
              fontWeight: FontWeight.bold,
            ),
          ),
        ],
      ),
    );
  }
}
