/// How spending compares with an even spread of the month's budget. Shared
/// by the Home card and the assistant so they never disagree: the assistant
/// used to call 61% over pace "slightly ahead" while Home said "Spending fast".
enum BudgetPace {
  onTrack('On track'),
  watch('Watch it'),
  fast('Spending fast'),
  over('Over budget');

  const BudgetPace(this.label);
  final String label;
}

class BudgetPeriod {
  const BudgetPeriod._();

  /// [paceDelta] is budget-% used minus month-% elapsed, in points.
  /// [projectedPercent] is the month-end estimate as a % of the budget: a
  /// month due to finish within budget is on track however early the rent
  /// went out, so the label never contradicts the estimate shown with it.
  static BudgetPace pace(double usedPercent, double paceDelta,
      {required double projectedPercent}) {
    if (usedPercent >= 100) return BudgetPace.over;
    if (projectedPercent <= 100) return BudgetPace.onTrack;
    return paceDelta > 15 ? BudgetPace.fast : BudgetPace.watch;
  }

  static String keyFor(DateTime date) {
    final month = date.month.toString().padLeft(2, '0');
    return '${date.year}-$month';
  }

  static DateTime startOfMonth(DateTime date) {
    return DateTime(date.year, date.month, 1);
  }

  static DateTime endOfMonth(DateTime date) {
    return DateTime(date.year, date.month + 1, 0, 23, 59, 59, 999);
  }

  static DateTime nextMonth(DateTime date) {
    return DateTime(date.year, date.month + 1, 1);
  }

  static int daysInMonth(DateTime date) {
    return DateTime(date.year, date.month + 1, 0).day;
  }

  static int daysElapsed(DateTime selectedMonth) {
    final now = DateTime.now();
    final monthStart = startOfMonth(selectedMonth);
    final days = daysInMonth(selectedMonth);

    if (monthStart.isAfter(DateTime(now.year, now.month, 1))) {
      return 0;
    }

    if (DateTime(selectedMonth.year, selectedMonth.month + 1, 0)
        .isBefore(DateTime(now.year, now.month, now.day))) {
      return days;
    }

    return (now.day - 1).clamp(0, days);
  }

  static int daysRemaining(DateTime selectedMonth) {
    final now = DateTime.now();
    final monthStart = startOfMonth(selectedMonth);
    final monthEnd = DateTime(selectedMonth.year, selectedMonth.month + 1, 0);

    if (monthStart.isAfter(DateTime(now.year, now.month, 1))) {
      return monthEnd.day;
    }

    if (monthEnd.isBefore(DateTime(now.year, now.month, now.day))) {
      return 0;
    }

    return monthEnd.day - now.day + 1;
  }
}
