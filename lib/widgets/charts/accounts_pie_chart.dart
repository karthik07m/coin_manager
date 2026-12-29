import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:provider/provider.dart';
import '../../models/account.dart';
import '../../models/category_amount.dart';
import '../../providers/account_provider.dart';
import '../../providers/transaction_provider.dart';
import '../../providers/settings_provider.dart';
import '../../utilities/constants.dart';
import '../../utilities/theme_helper.dart';
import '../../utilities/functions.dart';
import '../../utilities/responsive.dart';
import '../../screens/all_transactions_screen.dart';
import 'other_slice_label.dart';

class AccountsPieChart extends StatefulWidget {
  final DateTime currentMonth;

  const AccountsPieChart({
    super.key,
    required this.currentMonth,
  });

  @override
  State<AccountsPieChart> createState() => _AccountsPieChartState();
}

class _AccountsPieChartState extends State<AccountsPieChart>
    with SingleTickerProviderStateMixin {
  int? _touchedIndex;

  /// Unticked accounts. Everything else shows, including accounts added or
  /// first used later.
  final Set<int> _hiddenIds = {};

  // Animation controller for entrance animation
  late AnimationController _animationController;
  late Animation<double> _animation;

  @override
  void initState() {
    super.initState();
    _animationController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1500),
    );
    _animation = CurvedAnimation(
      parent: _animationController,
      curve: Curves.easeOutQuart,
    );

    // Start animation after a small delay
    Future.delayed(const Duration(milliseconds: 200), () {
      if (mounted) _animationController.forward();
    });
  }

  @override
  void dispose() {
    _animationController.dispose();
    super.dispose();
  }

  // Donut geometry scaled to the chart box so the ring fits narrow phones
  // and fills the space on tablets.
  double get _donutExtent {
    final size = MediaQuery.sizeOf(context);
    final chartBox = context.chartHeight(fraction: 0.36, min: 240, max: 360);
    final widthBox = size.width - 80; // card + page horizontal padding
    return math.min(chartBox, widthBox);
  }

  double get _centerSpaceRadius => (_donutExtent * 0.24).clamp(48.0, 88.0);
  double get _sectionRadius => (_donutExtent * 0.18).clamp(34.0, 66.0);

  @override
  Widget build(BuildContext context) {
    return Consumer3<AccountProvider, TransactionProvider, SettingsProvider>(
      builder: (context, accountProvider, transactionProvider, settingsProvider,
          child) {
        final currencySymbol = settingsProvider.currencySymbol;
        final accounts = accountProvider.accounts;
        final transactions = transactionProvider.transactions;

        // 1. Calculate spending per account
        final Map<int, double> accountSpending = {};

        // Initialize 0
        for (var account in accounts) {
          if (account.id != null) {
            accountSpending[account.id!] = 0.0;
          }
        }

        // Track Unknown/Deleted accounts
        double unknownSpending = 0.0;
        final unknownIds = <int>{};

        // Aggregate expenses
        for (var transaction in transactions) {
          if (transaction.isExpense && !transaction.excludedFromTotals) {
            final accId = transaction.accountId;
            final amt = transactionProvider.baseAmount(transaction);
            if (accountSpending.containsKey(accId)) {
              accountSpending[accId] = (accountSpending[accId] ?? 0.0) + amt;
            } else {
              unknownSpending += amt;
              unknownIds.add(accId);
            }
          }
        }

        // 2. Prepare list of accounts
        final spendingAccounts = List<Account>.from(accounts);

        // Add virtual unknown account if needed
        if (unknownSpending > 0) {
          final now = DateTime.now();
          final unknownAccount = Account(
            id: -1, // Special ID
            name: 'Unknown Account',
            icon: 'assets/categories/other.png', // Fallback icon
            color: 'FF9E9E9E', // Grey
            initialBalance: 0.0,
            currentBalance: 0.0,
            createdOn: now,
            modifiedOn: now,
          );
          spendingAccounts.add(unknownAccount);
          accountSpending[-1] = unknownSpending;
        }

        spendingAccounts.sort((a, b) {
          final spentA = accountSpending[a.id] ?? 0.0;
          final spentB = accountSpending[b.id] ?? 0.0;
          return spentB.compareTo(spentA); // Descending
        });

        final amounts = withDistinctColors(
          [
            for (final acc in spendingAccounts)
              CategoryAmount(
                id: acc.id!,
                name: acc.name,
                icon: acc.icon,
                color: Color(Account.colorFromHex(acc.color)),
                amount: accountSpending[acc.id] ?? 0.0,
                // Deleted accounts are listed as one, but filter by their own.
                ids: acc.id == -1 ? unknownIds : null,
              ),
          ],
          AppColors.categoryPalette,
        );

        // 3. The ticked ones. The slices, every percentage and the total all
        // come from this same list.
        final selected =
            amounts.where((acc) => !_hiddenIds.contains(acc.id)).toList();
        final displayAccounts = donutSlices(selected);
        final filteredTotal =
            selected.fold(0.0, (sum, acc) => sum + acc.amount);

        final hasSelection = selected.isNotEmpty;
        final isAnimating = _animationController.isAnimating;

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Header
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Text(
                    'Spending by Account',
                    style: AppTextStyles.h3.copyWith(
                      fontWeight: FontWeight.bold,
                      fontSize: 18,
                    ),
                  ),
                ),
                if (hasSelection)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: context.appAccent.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(
                        color: context.appAccent.withValues(alpha: 0.3),
                      ),
                    ),
                    child: Text(
                      UtilityFunction.addCommaWithSign(filteredTotal,
                          currencySymbol: currencySymbol),
                      style: AppTextStyles.bodyMedium.copyWith(
                        color: context.appAccentText,
                        fontWeight: FontWeight.bold,
                        fontSize: 14,
                      ),
                    ),
                  ),
              ],
            ),

            const SizedBox(height: 24),

            // Pie Chart
            if (hasSelection && filteredTotal > 0)
              SizedBox(
                height: context.chartHeight(fraction: 0.36, min: 240, max: 360),
                child: AnimatedBuilder(
                  animation: _animation,
                  builder: (context, child) {
                    return Stack(
                      children: [
                        PieChart(
                          PieChartData(
                            sections: _buildPieChartSections(
                                displayAccounts, filteredTotal),
                            sectionsSpace: 2,
                            centerSpaceRadius: _centerSpaceRadius,
                            borderData: FlBorderData(show: false),
                            startDegreeOffset: 270,
                            pieTouchData: PieTouchData(
                              // Same as the category chart: hold to
                              // highlight, tap to open.
                              touchCallback: (event, pieTouchResponse) {
                                final index = pieTouchResponse
                                    ?.touchedSection?.touchedSectionIndex;
                                final validIndex = index != null &&
                                    index >= 0 &&
                                    index < displayAccounts.length;

                                if (event is FlTapUpEvent) {
                                  if (validIndex) {
                                    HapticFeedback.selectionClick();
                                    _openTransactions(
                                        displayAccounts[index].ids);
                                  }
                                  setState(() => _touchedIndex = null);
                                  return;
                                }

                                final isEnd = event is FlPanEndEvent ||
                                    event is FlLongPressEnd;
                                setState(() {
                                  _touchedIndex =
                                      !isEnd && validIndex ? index : null;
                                });
                              },
                            ),
                          ),
                          duration: isAnimating
                              ? Duration.zero
                              : const Duration(milliseconds: 150),
                          curve: Curves.linear,
                        ),
                        // Center display (Total or Selected) - Tappable for all transactions
                        Center(
                          child: GestureDetector(
                            onTap: () {
                              final i = _touchedIndex;
                              if (i != null &&
                                  i >= 0 &&
                                  i < displayAccounts.length) {
                                _openTransactions(displayAccounts[i].ids);
                              } else {
                                // The list has to match the total above it,
                                // so unticked accounts stay out of it.
                                _openTransactions(
                                    selected.length == amounts.length
                                        ? null
                                        : {for (final a in selected) ...a.ids});
                              }
                            },
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  _touchedIndex != null &&
                                          _touchedIndex! >= 0 &&
                                          _touchedIndex! <
                                              displayAccounts.length
                                      ? displayAccounts[_touchedIndex!].name
                                      : 'Total',
                                  style: AppTextStyles.bodyMedium.copyWith(
                                    fontWeight: FontWeight.w600,
                                    fontSize: 15,
                                    letterSpacing: 0.2,
                                    color: context.textSecondary,
                                  ),
                                  textAlign: TextAlign.center,
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  _touchedIndex != null &&
                                          _touchedIndex! >= 0 &&
                                          _touchedIndex! <
                                              displayAccounts.length
                                      ? UtilityFunction.addCommaWithSign(
                                          displayAccounts[_touchedIndex!]
                                              .amount,
                                          currencySymbol: currencySymbol)
                                      : UtilityFunction.addCommaWithSign(
                                          filteredTotal,
                                          currencySymbol: currencySymbol),
                                  style: AppTextStyles.h2.copyWith(
                                    color: context.appAccentText,
                                    fontWeight: FontWeight.bold,
                                    fontSize: 22,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                // View Details hint
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 4,
                                  ),
                                  decoration: BoxDecoration(
                                    color: context.appAccent
                                        .withValues(alpha: 0.1),
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        Icons.touch_app,
                                        size: 14,
                                        color: context.appAccent,
                                      ),
                                      const SizedBox(width: 4),
                                      Text(
                                        'View Details',
                                        style: AppTextStyles.bodySmall.copyWith(
                                          color: context.appAccentText,
                                          fontWeight: FontWeight.w600,
                                          fontSize: 11,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    );
                  },
                ),
              )
            else
              Container(
                height: 260,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: context.appSurfaceLight.withValues(alpha: 0.3),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: AppColors.divider.withValues(alpha: 0.3),
                  ),
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      Icons.pie_chart_outline,
                      size: 48,
                      color: context.textSecondary.withValues(alpha: 0.4),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      hasSelection
                          ? 'No spending this month'
                          : 'No accounts selected',
                      style: AppTextStyles.bodyMedium.copyWith(
                        color: context.textSecondary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),

            const SizedBox(height: 28),

            // Accounts List
            ListView.separated(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: amounts.length,
              separatorBuilder: (context, index) => const SizedBox(height: 14),
              itemBuilder: (context, index) {
                final account = amounts[index];
                final spentAmount = account.amount;
                final percentage = filteredTotal > 0
                    ? (spentAmount / filteredTotal * 100)
                    : 0.0;
                final isSelected = !_hiddenIds.contains(account.id);
                final color = account.color;

                return InkWell(
                  onTap: () {
                    HapticFeedback.selectionClick();
                    _openTransactions(account.ids);
                  },
                  borderRadius: BorderRadius.circular(16),
                  child: Container(
                    padding: const EdgeInsets.fromLTRB(2, 6, 14, 6),
                    decoration: BoxDecoration(
                      color: context.appBackground,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: isSelected
                            ? color.withValues(alpha: 0.3)
                            : AppColors.divider.withValues(alpha: 0.2),
                        width: 1,
                      ),
                    ),
                    child: Row(
                      children: [
                        // Shows or hides it in the chart; the rest of the
                        // row opens its transactions.
                        SizedBox(
                          height: 48,
                          width: 48,
                          child: Checkbox(
                            semanticLabel: 'Show ${account.name} in the chart',
                            value: isSelected,
                            onChanged: (value) {
                              setState(() {
                                if (value == true) {
                                  _hiddenIds.remove(account.id);
                                } else {
                                  _hiddenIds.add(account.id);
                                }
                                _touchedIndex = null;
                              });
                            },
                            activeColor: color,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(4),
                            ),
                          ),
                        ),
                        // Icon
                        Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: isSelected
                                ? color.withValues(alpha: 0.15)
                                : AppColors.divider.withValues(alpha: 0.3),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Icon(
                            _getIconData(account.icon),
                            size: 20,
                            color: isSelected
                                ? color
                                : context.textSecondary.withValues(alpha: 0.6),
                          ),
                        ),
                        const SizedBox(width: 12),
                        // Details
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                account.name,
                                style: AppTextStyles.bodyMedium.copyWith(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 14,
                                  color:
                                      isSelected ? null : context.textSecondary,
                                ),
                              ),
                              const SizedBox(height: 2),
                              if (isSelected && spentAmount > 0)
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(2),
                                  child: LinearProgressIndicator(
                                    value: percentage / 100,
                                    backgroundColor: AppColors.divider
                                        .withValues(alpha: 0.2),
                                    valueColor: AlwaysStoppedAnimation<Color>(
                                      color,
                                    ),
                                    minHeight: 4,
                                  ),
                                ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 12),
                        // Balance (Spent)
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text(
                              UtilityFunction.addCommaWithSign(spentAmount,
                                  currencySymbol: currencySymbol),
                              style: AppTextStyles.h3.copyWith(
                                color: isSelected
                                    ? context.textPrimary
                                    : context.textSecondary,
                                fontWeight: FontWeight.bold,
                                fontSize: 15,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              isSelected
                                  ? shareLabel(percentage)
                                  : 'Hidden',
                              style: AppTextStyles.bodySmall.copyWith(
                                color: context.textSecondary,
                                fontWeight: FontWeight.w600,
                                fontSize: 11,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(width: 8),
                        Icon(
                          Icons.chevron_right_rounded,
                          size: 20,
                          color: (isSelected ? color : context.textSecondary)
                              .withValues(alpha: 0.8),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ],
        );
      },
    );
  }

  List<PieChartSectionData> _buildPieChartSections(
      List<CategoryAmount> accounts, double totalVisible) {
    if (totalVisible <= 0) {
      return [
        PieChartSectionData(
          color: Colors.transparent,
          value: 100,
          radius: 45,
          showTitle: false,
        ),
      ];
    }

    final sections = <PieChartSectionData>[];
    final anim = _animation.value;
    var before = 0.0; // Share of the slices already placed.

    for (int i = 0; i < accounts.length; i++) {
      final acc = accounts[i];
      final spentAmount = acc.amount;

      final isTouched = _touchedIndex == i;
      final radius =
          isTouched ? _sectionRadius * 1.1 : _sectionRadius;
      final percentage =
          totalVisible > 0 ? (spentAmount / totalVisible * 100) : 0.0;
      final color = acc.color;
      final titleStyle = AppTextStyles.bodySmall.copyWith(
        color: onSliceColor(color),
        fontWeight: FontWeight.bold,
        fontSize: isTouched ? 14 : 12,
      );

      sections.add(PieChartSectionData(
        color: color,
        value: spentAmount,
        radius: radius,
        title: sliceTitle(acc.name, percentage,
            middle: 270 + (before + percentage / 2) * 3.6,
            inner: _centerSpaceRadius,
            outer: _centerSpaceRadius + radius,
            style: titleStyle,
            textScaler: MediaQuery.textScalerOf(context)),
        titleStyle: titleStyle,
        badgeWidget: acc.id == otherSliceId
            ? (anim >= 0.99
                ? OtherSliceLabel(
                    text: acc.name,
                    color: color,
                    onTap: () => _openTransactions(acc.ids),
                  )
                : null)
            : isTouched || (anim >= 0.99 && percentage.round() >= 6)
                ? SliceBadge(
                    color: color,
                    large: isTouched,
                    icon: (size) =>
                        Icon(_getIconData(acc.icon), size: size, color: color),
                  )
                : null,
        badgePositionPercentageOffset: 1.35,
      ));
      before += percentage;
    }

    // Dummy section for sweep animation
    if (anim < 1.0 && anim > 0.0) {
      final dummyVal = totalVisible * (1.0 - anim) / anim;
      sections.add(PieChartSectionData(
        color: Colors.transparent,
        value: dummyVal,
        radius: 48,
        showTitle: false,
      ));
    } else if (anim <= 0.0) {
      return [
        PieChartSectionData(
          color: Colors.transparent,
          value: 100,
          radius: 50,
          showTitle: false,
        ),
      ];
    }

    return sections;
  }

  /// Null opens every account.
  void _openTransactions(Set<int>? accountIds) {
    AllTransactionsScreen.openMonth(context, widget.currentMonth,
            accountIds: accountIds)
        .then((_) {
      if (mounted) setState(() => _touchedIndex = null);
    });
  }

  IconData _getIconData(String iconName) {
    switch (iconName) {
      case 'wallet':
        return Icons.account_balance_wallet;
      case 'account_balance':
        return Icons.account_balance;
      case 'credit_card':
        return Icons.credit_card;
      case 'payment':
        return Icons.payment;
      case 'savings':
        return Icons.savings;
      default:
        return Icons.account_balance_wallet;
    }
  }
}
