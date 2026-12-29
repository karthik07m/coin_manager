import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../models/transaction.dart';
import '../providers/category_provider.dart';
import '../providers/transaction_provider.dart';
import '../providers/monthly_budget_provider.dart';
import '../providers/settings_provider.dart';
import '../utilities/constants.dart';
import '../utilities/functions.dart';
import '../utilities/theme_helper.dart';
import '../utilities/budget_period.dart';
import '../utilities/budget_projection.dart';
import '../utilities/budget_scope_summary.dart';
import 'tappable.dart';

/// Monthly budget summary card: one hero number (remaining), one progress
/// bar with a "today" pace marker, and a flat row of the three stats that
/// actually matter. Modeled on mainstream personal-finance apps.
class QuickStatsWidget extends StatelessWidget {
  final Function(int)? onTabSelected;

  /// Where a tap goes when the card isn't acting as a shortcut to the budget
  /// tab — on the budget screen itself it opens the editor.
  final VoidCallback? onTap;
  final DateTime selectedMonth;

  const QuickStatsWidget({
    super.key,
    this.onTabSelected,
    this.onTap,
    required this.selectedMonth,
  });

  Color _statusColor(double budgetUsedPercent, double paceDelta) {
    if (budgetUsedPercent >= 100 || paceDelta > 15) return AppColors.negative;
    if (budgetUsedPercent >= 80 || paceDelta > 6) return AppColors.warning;
    return AppColors.positive;
  }

  String _statusText(double budgetUsedPercent, double paceDelta) =>
      BudgetPeriod.pace(budgetUsedPercent, paceDelta).label;

  @override
  Widget build(BuildContext context) {
    return Consumer3<TransactionProvider, MonthlyBudgetProvider,
        SettingsProvider>(
      builder:
          (context, transactionProvider, budgetProvider, settingsProvider, _) {
        final currentMonth = BudgetPeriod.keyFor(selectedMonth);
        final startDate = BudgetPeriod.startOfMonth(selectedMonth);
        final endDate = BudgetPeriod.endOfMonth(selectedMonth);
        final currencySymbol = settingsProvider.currencySymbol;

        final totalBudget = budgetProvider.effectiveTotalBudget(currentMonth);
        final allMonthExpenses = transactionProvider.transactions
            .where((transaction) =>
                transaction.isExpense &&
                !transaction.excludedFromTotals &&
                !transaction.date.isBefore(startDate) &&
                !transaction.date.isAfter(endDate))
            .toList();

        // A category-scoped budget only measures the categories it covers;
        // the rest is reported separately rather than dropped.
        final categoryProvider = Provider.of<CategoryProvider>(context);
        final budgetedCategoryIds = BudgetScopeSummary.budgetedCategoryIds(
          categories: categoryProvider.categories,
          budgetFor: (name) => budgetProvider.getBudget(name, currentMonth),
        );
        BudgetScopeSummary inScope(List<Transaction> expenses) =>
            BudgetScopeSummary.compute(
              monthExpenses: expenses,
              amountOf: transactionProvider.baseAmount,
              scope: budgetProvider.getScope(currentMonth),
              budgetedCategoryIds: budgetedCategoryIds,
            );
        final summary = inScope(allMonthExpenses);
        final monthExpenses = summary.countedExpenses;
        final totalExpenses = summary.countedSpent;
        final budgetRemaining = totalBudget - totalExpenses;
        final budgetUsedPercent =
            totalBudget > 0 ? (totalExpenses / totalBudget * 100) : 0.0;

        final now = DateTime.now();
        final lastDayOfMonth =
            DateTime(selectedMonth.year, selectedMonth.month + 1, 0);
        final isCurrentMonth =
            selectedMonth.year == now.year && selectedMonth.month == now.month;
        final isPastMonth =
            selectedMonth.isBefore(DateTime(now.year, now.month, 1));

        final daysRemaining = isCurrentMonth
            ? (lastDayOfMonth.day - now.day + 1)
            : isPastMonth
                ? 0
                : lastDayOfMonth.day;
        final daysInMonth = lastDayOfMonth.day;
        final daysElapsed = isCurrentMonth
            ? (daysInMonth - daysRemaining)
            : isPastMonth
                ? daysInMonth
                : 0;
        final elapsedForPace = daysElapsed <= 0 ? 1 : daysElapsed;
        final calendarProgress =
            (elapsedForPace / daysInMonth * 100).clamp(0.0, 100.0);

        // Today's spending is in the total, so today is in the day count.
        final avgDailySpending =
            totalExpenses / (isCurrentMonth ? now.day : daysInMonth);
        final safeDailyBudget = daysRemaining > 0 && budgetRemaining > 0
            ? budgetRemaining / daysRemaining
            : 0.0;
        // Fixed bills count once; only variable spending extrapolates.
        final projectedSpend = BudgetProjection.compute(
          monthExpensesToDate: monthExpenses,
          // Same scope as the spending, or rent still due counted against a
          // groceries-only budget.
          upcomingRecurring:
              inScope(transactionProvider.allUpcomingTransactions)
                  .countedExpenses,
          amountOf: transactionProvider.baseAmount,
          selectedMonth: selectedMonth,
          totalBudget: totalBudget,
        ).projected;
        final paceDelta =
            totalBudget > 0 ? budgetUsedPercent - calendarProgress : 0.0;

        // Pace only means something while the month is running: a finished
        // month at 85% said "Watch it".
        final isOver = budgetRemaining < 0;
        final statusColor = isCurrentMonth
            ? _statusColor(budgetUsedPercent, paceDelta)
            : isOver
                ? AppColors.negative
                : AppColors.positive;
        final statusText = isCurrentMonth
            ? _statusText(budgetUsedPercent, paceDelta)
            : isOver
                ? 'Over budget'
                : isPastMonth
                    ? 'Under budget'
                    : 'Not started';
        final monthName = DateFormat('MMMM').format(selectedMonth);

        String money(double v) => UtilityFunction.formatMoney(v,
            symbol: currencySymbol, showDecimals: true);

        return Tappable(
          color: context.appSurface,
          borderRadius: AppDimensions.radiusLarge,
          padding: const EdgeInsets.all(AppDimensions.spacing16),
          onTap: () {
            if (onTap != null) {
              onTap!();
              return;
            }
            onTabSelected?.call(2);
          },
          child: totalBudget <= 0
              ? _buildNoBudgetState(context, monthName)
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Header
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Flexible(
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Flexible(
                                // Matches the "Accounts" header above it.
                                child: Text(
                                  'Monthly budget',
                                  style: AppTextStyles.sectionTitle.copyWith(
                                    color: context.textSecondary,
                                  ),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              // The denominator isn't "everything" here, so
                              // label it rather than let the % look wrong.
                              if (summary.isCategoryScoped) ...[
                                const SizedBox(width: 6),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 6, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: context.appAccent
                                        .withValues(alpha: 0.15),
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                  child: Text(
                                    'Categories',
                                    style: AppTextStyles.caption.copyWith(
                                      color: context.appAccentText,
                                      fontSize: 9,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 4),
                          decoration: BoxDecoration(
                            color: statusColor.withValues(alpha: 0.15),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Text(
                            statusText,
                            style: AppTextStyles.caption.copyWith(
                              color: statusColor,
                              fontWeight: FontWeight.w600,
                              fontSize: 11,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),

                    // Hero: remaining amount
                    RichText(
                      text: TextSpan(
                        children: [
                          TextSpan(
                            text: money(budgetRemaining.abs()),
                            style: AppTextStyles.h1.copyWith(
                              fontSize: 30,
                              color: budgetRemaining >= 0
                                  ? context.textPrimary
                                  : AppColors.negative,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          TextSpan(
                            text: budgetRemaining >= 0 ? '  left' : '  over',
                            style: AppTextStyles.bodyMedium.copyWith(
                              color: context.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      // 10x over usually means a mistyped budget, not a
                      // spending spree: nudge instead of shouting a number.
                      budgetUsedPercent >= 1000
                          ? 'of ${money(totalBudget)} · looks too low, tap to update'
                          : isCurrentMonth
                              ? 'of ${money(totalBudget)} · $daysRemaining ${daysRemaining == 1 ? 'day' : 'days'} to go'
                              : 'of ${money(totalBudget)} budget',
                      style: AppTextStyles.bodySmall.copyWith(
                        color: context.textSecondary,
                        fontSize: 12,
                      ),
                    ),
                    const SizedBox(height: 14),

                    // One bar. Fill = spent. Tick = where "today" sits.
                    _buildPaceBar(
                      context,
                      spentFraction: (budgetUsedPercent / 100).clamp(0.0, 1.0),
                      todayFraction: (calendarProgress / 100).clamp(0.0, 1.0),
                      showTodayMarker: isCurrentMonth,
                      statusColor: statusColor,
                    ),
                    const SizedBox(height: 8),
                    // Flexible on both sides: "Spent 999%+ of budget" next to
                    // "Day 30 of 31" overflows a narrow phone by a few pixels,
                    // and a hard overflow stripe is worse than an ellipsis.
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        // Colour-matched to the fill so it's clearly the bar's value.
                        Flexible(
                          child: Text(
                            'Spent ${UtilityFunction.budgetPercent(budgetUsedPercent)} of budget',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTextStyles.caption.copyWith(
                              color: context.textSecondary,
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              letterSpacing: 0,
                            ),
                          ),
                        ),
                        if (isCurrentMonth) ...[
                          const SizedBox(width: 8),
                          Flexible(
                            child: Text(
                              'Day ${now.day} of $daysInMonth',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppTextStyles.caption.copyWith(
                                color: context.textSecondary
                                    .withValues(alpha: 0.8),
                                fontSize: 11,
                                letterSpacing: 0,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    // Spending the budget deliberately ignores still has to be
                    // visible, or the card reads as "all my spending".
                    if (summary.isCategoryScoped &&
                        summary.unbudgetedSpent > 0) ...[
                      const SizedBox(height: 6),
                      Text(
                        '+ ${money(summary.unbudgetedSpent)} unbudgeted this month',
                        style: AppTextStyles.caption.copyWith(
                          color: context.textSecondary,
                          fontSize: 11,
                          letterSpacing: 0,
                        ),
                      ),
                    ],
                    if (isCurrentMonth || isPastMonth)
                      const SizedBox(height: 16),

                    // Flat stat row — no rainbow tiles. Nothing to report for
                    // a month that hasn't started.
                    if (isCurrentMonth || isPastMonth)
                      Container(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        decoration: BoxDecoration(
                          // Tonal inset: the old fill matched the card, so only its
                          // outline showed. A faint tint separates it without one.
                          color: context.textPrimary.withValues(alpha: 0.04),
                          borderRadius: BorderRadius.circular(12),
                          border: context.cardBorder,
                        ),
                        child: Row(
                          children: [
                            _buildStat(
                              context,
                              value: money(isPastMonth
                                  ? totalExpenses
                                  : safeDailyBudget),
                              label:
                                  isPastMonth ? 'Total spent' : 'Left per day',
                            ),
                            _statDivider(context),
                            _buildStat(
                              context,
                              value: money(avgDailySpending),
                              label: 'Avg spent/day',
                            ),
                            if (isCurrentMonth) ...[
                              _statDivider(context),
                              _buildStat(
                                context,
                                value: money(projectedSpend),
                                label: projectedSpend > totalBudget
                                    ? 'Month end · over'
                                    : 'By month end',
                              ),
                            ],
                          ],
                        ),
                      ),
                    if (isCurrentMonth) ...[
                      const SizedBox(height: 12),
                      _buildInsightFooter(
                        context,
                        monthExpenses: monthExpenses,
                        amountOf: transactionProvider.baseAmount,
                        projectedSpend: projectedSpend,
                        totalBudget: totalBudget,
                        currencySymbol: currencySymbol,
                      ),
                    ],
                  ],
                ),
        );
      },
    );
  }

  Widget _buildNoBudgetState(BuildContext context, String monthName) {
    return Row(
      children: [
        Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: context.appAccent.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Icon(
            Icons.account_balance_wallet_outlined,
            size: 22,
            color: context.appAccent,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'No budget set for $monthName',
                style: AppTextStyles.bodyMedium.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                'Set one to track spending pace',
                style: AppTextStyles.caption.copyWith(
                  color: context.textSecondary,
                  fontSize: 11,
                  letterSpacing: 0,
                ),
              ),
            ],
          ),
        ),
        Icon(
          Icons.arrow_forward_ios,
          size: 14,
          color: context.textSecondary,
        ),
      ],
    );
  }

  /// Progress bar: colored fill = how much of the budget is spent; a labeled
  /// "TODAY" marker = how far through the month you are. When the fill is past
  /// the marker you're spending faster than the month is elapsing.
  Widget _buildPaceBar(
    BuildContext context, {
    required double spentFraction,
    required double todayFraction,
    required bool showTodayMarker,
    required Color statusColor,
  }) {
    const double barHeight = 12;
    const double labelWidth = 62;
    // Space reserved above the bar for the TODAY label + pointer.
    final double topInset = showTodayMarker ? 22 : 0;

    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final markerX = (width * todayFraction).clamp(0.0, width);

        return SizedBox(
          height: topInset + barHeight,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              // "TODAY" label + downward caret, centered over the marker.
              if (showTodayMarker)
                Positioned(
                  left:
                      (markerX - labelWidth / 2).clamp(0.0, width - labelWidth),
                  top: 0,
                  width: labelWidth,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'Today',
                        textAlign: TextAlign.center,
                        style: AppTextStyles.caption.copyWith(
                          color: context.textPrimary.withValues(alpha: 0.9),
                          fontSize: 9,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
              // Caret pinned exactly at the marker (independent of the label
              // box, so it stays aligned even when the label is clamped).
              if (showTodayMarker)
                Positioned(
                  left: markerX - 4,
                  top: 13,
                  child: CustomPaint(
                    size: const Size(8, 5),
                    painter: _CaretPainter(
                      context.textPrimary.withValues(alpha: 0.9),
                    ),
                  ),
                ),
              // Track
              Positioned(
                left: 0,
                right: 0,
                top: topInset,
                height: barHeight,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: AppColors.divider.withValues(alpha: 0.35),
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
              ),
              // Fill (spent)
              Positioned(
                left: 0,
                top: topInset,
                height: barHeight,
                width: width * spentFraction,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: statusColor,
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
              ),
              // Today tick through the bar.
              if (showTodayMarker)
                Positioned(
                  left: (markerX - 1.25).clamp(0.0, width - 2.5),
                  top: topInset - 2,
                  height: barHeight + 4,
                  width: 2.5,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: context.textPrimary.withValues(alpha: 0.9),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  /// One plain-English line: the month-end verdict plus what's driving
  /// spending (absorbs what the separate Spending Forecast card used to say).
  Widget _buildInsightFooter(
    BuildContext context, {
    required List<Transaction> monthExpenses,
    required double Function(Transaction) amountOf,
    required double projectedSpend,
    required double totalBudget,
    required String currencySymbol,
  }) {
    final delta = projectedSpend - totalBudget;
    final isOver = delta > 0;

    // Top spending category this month.
    final totalsByCategory = <int, double>{};
    for (final t in monthExpenses) {
      totalsByCategory[t.categoryId] =
          (totalsByCategory[t.categoryId] ?? 0) + amountOf(t);
    }
    String? topCategoryText;
    if (totalsByCategory.isNotEmpty) {
      final top =
          totalsByCategory.entries.reduce((a, b) => a.value >= b.value ? a : b);
      final categoryProvider =
          Provider.of<CategoryProvider>(context, listen: false);
      final name = categoryProvider.categoryMap[top.key]?.name;
      if (name != null) {
        topCategoryText =
            '$name is the top spend (${UtilityFunction.formatMoney(top.value, symbol: currencySymbol)})';
      }
    }

    final verdict = isOver
        ? 'At this pace you may end ${UtilityFunction.formatMoney(delta, symbol: currencySymbol)} over.'
        : 'On pace to finish ${UtilityFunction.formatMoney(delta.abs(), symbol: currencySymbol)} under budget.';

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(
          isOver ? Icons.trending_up_rounded : Icons.check_circle_outline,
          size: 15,
          color: isOver ? AppColors.warning : AppColors.positive,
        ),
        const SizedBox(width: 7),
        Expanded(
          child: Text(
            topCategoryText != null ? '$verdict $topCategoryText.' : verdict,
            style: AppTextStyles.caption.copyWith(
              color: context.textSecondary,
              fontSize: 11.5,
              letterSpacing: 0,
              height: 1.4,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildStat(
    BuildContext context, {
    required String value,
    required String label,
    Color? valueColor,
  }) {
    return Expanded(
      child: Column(
        children: [
          Text(
            value,
            style: AppTextStyles.bodyMedium.copyWith(
              color: valueColor ?? context.textPrimary,
              fontWeight: FontWeight.bold,
              fontSize: 15,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: 3),
          Text(
            label,
            style: AppTextStyles.caption.copyWith(
              color: context.textSecondary,
              fontSize: 10,
              letterSpacing: 0.3,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }

  Widget _statDivider(BuildContext context) {
    return Container(
      width: 1,
      height: 28,
      color: AppColors.divider.withValues(alpha: 0.5),
    );
  }
}

/// Small downward-pointing triangle under the "TODAY" label.
class _CaretPainter extends CustomPainter {
  final Color color;
  _CaretPainter(this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = color;
    final path = Path()
      ..moveTo(0, 0)
      ..lineTo(size.width, 0)
      ..lineTo(size.width / 2, size.height)
      ..close();
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(_CaretPainter oldDelegate) => oldDelegate.color != color;
}
