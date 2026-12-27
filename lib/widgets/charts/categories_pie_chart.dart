import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:intl/intl.dart';
import '../../models/category_amount.dart';
import '../../utilities/constants.dart';
import '../../utilities/theme_helper.dart';
import '../../utilities/functions.dart';
import '../../utilities/responsive.dart';
import '../../screens/all_transactions_screen.dart';
import 'other_slice_label.dart';

class CategoriesPieChart extends StatefulWidget {
  final double screenHeight;
  final List<CategoryAmount> categories;
  final DateTime currentMonth;

  /// Spending per category id in the month before. Empty means there is
  /// nothing to compare with, so rows show no change.
  final Map<int, double> previousAmounts;
  final int resetSelectionToken;

  const CategoriesPieChart({
    super.key,
    required this.screenHeight,
    required this.categories,
    required this.currentMonth,
    this.previousAmounts = const {},
    this.resetSelectionToken = 0,
  });

  @override
  CategoriesPieChartState createState() => CategoriesPieChartState();
}

class CategoriesPieChartState extends State<CategoriesPieChart>
    with SingleTickerProviderStateMixin {
  static const Duration _selectionAnimationDuration =
      Duration(milliseconds: 260);
  static const Curve _selectionAnimationCurve = Curves.easeOutCubic;

  int? _touchedIndex;

  /// Unticked categories. Everything else shows, including categories that
  /// appear later.
  final Set<int> _hiddenIds = {};

  // Animation controller for entrance animation
  late AnimationController _animationController;
  late Animation<double> _animation;

  @override
  void initState() {
    super.initState();
    _animationController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1500), // Slower, premium feel
    );
    _animation = CurvedAnimation(
      parent: _animationController,
      curve: Curves.easeOutQuart, // Very smooth deceleration
    );

    // Start animation after a small delay to allow UI to settle
    Future.delayed(const Duration(milliseconds: 200), () {
      if (mounted) _animationController.forward();
    });
  }

  @override
  void dispose() {
    _animationController.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant CategoriesPieChart oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.resetSelectionToken != widget.resetSelectionToken ||
        oldWidget.currentMonth != widget.currentMonth) {
      _hiddenIds.clear();
      _touchedIndex = null;
    }
  }

  void _setSelected(int id, bool selected) {
    setState(() {
      selected ? _hiddenIds.remove(id) : _hiddenIds.add(id);
      _touchedIndex = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    // 1. Sort all categories by amount descending
    final sortedCategories = withDistinctColors(
      List.of(widget.categories)..sort((a, b) => b.amount.compareTo(a.amount)),
      AppColors.categoryPalette,
    );

    // 2. The ticked ones. The slices, every percentage and the total all come
    // from this same list.
    final selected = sortedCategories
        .where((cat) => !_hiddenIds.contains(cat.id))
        .toList();
    final displayCategories = donutSlices(selected);
    final selectedTotal = selected.fold(0.0, (sum, cat) => sum + cat.amount);

    final hasSelection = displayCategories.isNotEmpty;
    // Don't use swap animation during the entrance sweep to avoid lag
    // Use it only for touch interactions after entrance is done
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
                'Spending Breakdown',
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
                  UtilityFunction.addCommaWithSign(selectedTotal),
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

        AnimatedSwitcher(
          duration: _selectionAnimationDuration,
          switchInCurve: _selectionAnimationCurve,
          switchOutCurve: Curves.easeInCubic,
          child: hasSelection
              ? SizedBox(
                  key: const ValueKey('category-chart'),
                  height: context.chartHeight(fraction: 0.36, min: 240, max: 360),
                  child: AnimatedBuilder(
                    animation: _animation,
                    builder: (context, child) {
                      return Stack(
                        clipBehavior: Clip.none,
                        children: [
                          PieChart(
                            PieChartData(
                              sections:
                                  _buildPieChartSections(displayCategories),
                              sectionsSpace:
                                  2, // Small gap for professional look
                              centerSpaceRadius: _centerSpaceRadius, // Donut
                              borderData: FlBorderData(show: false),
                              startDegreeOffset: 270, // Start from top
                              pieTouchData: PieTouchData(
                                touchCallback: (event, pieTouchResponse) {
                                  final index = pieTouchResponse
                                      ?.touchedSection?.touchedSectionIndex;
                                  final validIndex = index != null &&
                                      index >= 0 &&
                                      index < displayCategories.length;

                                  // Release over a slice → open its list.
                                  if (event is FlTapUpEvent) {
                                    if (validIndex) {
                                      HapticFeedback.selectionClick();
                                      _openTransactions(
                                          displayCategories[index].ids);
                                    }
                                    setState(() => _touchedIndex = null);
                                    return;
                                  }

                                  // Press / drag → highlight the slice.
                                  final isEnd = event is FlPanEndEvent ||
                                      event is FlLongPressEnd;
                                  setState(() {
                                    _touchedIndex =
                                        isEnd ? null : (validIndex ? index : null);
                                  });
                                },
                              ),
                            ),
                            duration: isAnimating
                                ? Duration.zero
                                : _selectionAnimationDuration,
                            curve: _selectionAnimationCurve,
                          ),
                          // Center display: total, or the selected slice's
                          // name / amount / share. Tappable to open the list.
                          Center(
                            child: Builder(
                              builder: (context) {
                                final bool hasTouched = _touchedIndex != null &&
                                    _touchedIndex! >= 0 &&
                                    _touchedIndex! < displayCategories.length;
                                final CategoryAmount? sel = hasTouched
                                    ? displayCategories[_touchedIndex!]
                                    : null;
                                final double selPct =
                                    (sel != null && selectedTotal > 0)
                                        ? sel.amount / selectedTotal * 100
                                        : 0.0;
                                final Color selColor =
                                    hasTouched && sel != null
                                        ? sel.color
                                        : context.appAccentText;

                                return GestureDetector(
                                  // The list has to match the total above it,
                                  // so unticked categories stay out of it.
                                  onTap: () => _openTransactions(sel?.ids ??
                                      (selected.length ==
                                              sortedCategories.length
                                          ? null
                                          : {
                                              for (final c in selected) c.id
                                            })),
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Text(
                                        sel?.name ?? 'Total',
                                        style:
                                            AppTextStyles.bodyMedium.copyWith(
                                          fontWeight: FontWeight.w600,
                                          fontSize: 14,
                                          letterSpacing: 0.2,
                                          color: hasTouched
                                              ? selColor
                                              : context.textSecondary,
                                        ),
                                        textAlign: TextAlign.center,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                      const SizedBox(height: 4),
                                      Text(
                                        UtilityFunction.addCommaWithSign(
                                            sel?.amount ?? selectedTotal),
                                        style: AppTextStyles.h2.copyWith(
                                          color: hasTouched
                                              ? selColor
                                              : context.appAccentText,
                                          fontWeight: FontWeight.bold,
                                          fontSize: 22,
                                        ),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                      const SizedBox(height: 6),
                                      // Selected → its share of spending;
                                      // otherwise a "tap to view" hint.
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 10,
                                          vertical: 4,
                                        ),
                                        decoration: BoxDecoration(
                                          color: (hasTouched
                                                  ? selColor
                                                  : context.appAccent)
                                              .withValues(alpha: 0.12),
                                          borderRadius:
                                              BorderRadius.circular(12),
                                        ),
                                        child: hasTouched
                                            ? Text(
                                                '${selPct.toStringAsFixed(selPct < 10 ? 1 : 0)}% of spending',
                                                style: AppTextStyles.bodySmall
                                                    .copyWith(
                                                  color: selColor,
                                                  fontWeight: FontWeight.w700,
                                                  fontSize: 11,
                                                ),
                                              )
                                            : Row(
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
                                                    style: AppTextStyles
                                                        .bodySmall
                                                        .copyWith(
                                                      color: context.appAccentText,
                                                      fontWeight:
                                                          FontWeight.w600,
                                                      fontSize: 11,
                                                    ),
                                                  ),
                                                ],
                                              ),
                                      ),
                                    ],
                                  ),
                                );
                              },
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                )
              : _buildEmptyState(context),
        ),

        const SizedBox(height: 28),

        // An unfinished month against a whole one: say so.
        if (widget.previousAmounts.isNotEmpty &&
            sortedCategories.isNotEmpty &&
            DateUtils.isSameMonth(widget.currentMonth, DateTime.now()))
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Text(
              'This month so far, compared with all of $_previousMonthName',
              style: AppTextStyles.caption.copyWith(
                color: context.textSecondary,
                fontSize: 12,
              ),
            ),
          ),

        // Categories List
        ListView.separated(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: sortedCategories.length,
          separatorBuilder: (context, index) => const SizedBox(height: 14),
          itemBuilder: (context, index) {
            final category = sortedCategories[index];
            final percentage = selectedTotal > 0
                ? (category.amount / selectedTotal * 100)
                : 0.0;
            final isSelected = !_hiddenIds.contains(category.id);
            final color = category.color;

            return InkWell(
              onTap: () {
                _setSelected(category.id, !isSelected);
              },
              borderRadius: BorderRadius.circular(16),
              child: AnimatedContainer(
                duration: _selectionAnimationDuration,
                curve: _selectionAnimationCurve,
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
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
                    // Checkbox
                    SizedBox(
                      height: 24,
                      width: 24,
                      child: Checkbox(
                        value: isSelected,
                        onChanged: (value) {
                          _setSelected(category.id, value == true);
                        },
                        activeColor: color,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(4),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    // Icon
                    AnimatedContainer(
                      duration: _selectionAnimationDuration,
                      curve: _selectionAnimationCurve,
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: isSelected
                            ? color.withValues(alpha: 0.15)
                            : AppColors.divider.withValues(alpha: 0.3),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: AnimatedOpacity(
                        duration: _selectionAnimationDuration,
                        curve: _selectionAnimationCurve,
                        opacity: isSelected ? 1 : 0.45,
                        child: Image.asset(
                          category.icon,
                          width: 20,
                          height: 20,
                          colorBlendMode:
                              isSelected ? null : BlendMode.saturation,
                          color: isSelected
                              ? null
                              : context.textSecondary.withValues(alpha: 0.3),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    // Category details
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            category.name,
                            style: AppTextStyles.bodyMedium.copyWith(
                              fontWeight: FontWeight.bold,
                              fontSize: 14,
                              color: isSelected ? null : context.textSecondary,
                            ),
                          ),
                          const SizedBox(height: 2),
                          TweenAnimationBuilder<double>(
                            tween: Tween<double>(
                              begin: 0,
                              end: isSelected ? percentage / 100 : 0,
                            ),
                            duration: _selectionAnimationDuration,
                            curve: _selectionAnimationCurve,
                            builder: (context, value, child) {
                              return ClipRRect(
                                borderRadius: BorderRadius.circular(2),
                                child: LinearProgressIndicator(
                                  value: value,
                                  backgroundColor:
                                      AppColors.divider.withValues(alpha: 0.2),
                                  valueColor: AlwaysStoppedAnimation<Color>(
                                    isSelected
                                        ? color
                                        : context.textSecondary
                                            .withValues(alpha: 0.3),
                                  ),
                                  minHeight: 4,
                                ),
                              );
                            },
                          ),
                          if (widget.previousAmounts.isNotEmpty) ...[
                            const SizedBox(height: 6),
                            _buildChange(category),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    // Amount + share of spending
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        AnimatedDefaultTextStyle(
                          duration: _selectionAnimationDuration,
                          curve: _selectionAnimationCurve,
                          // Text stays in the text colour: yellow or light
                          // green figures were unreadable on a light theme.
                          style: AppTextStyles.h3.copyWith(
                            color: isSelected
                                ? context.textPrimary
                                : context.textSecondary,
                            fontWeight: FontWeight.bold,
                            fontSize: 15,
                          ),
                          child: Text(
                            UtilityFunction.addCommaWithSign(category.amount),
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          isSelected
                              ? '${percentage < 10 ? percentage.toStringAsFixed(1) : percentage.round()}%'
                              : 'Hidden',
                          style: AppTextStyles.bodySmall.copyWith(
                            color: context.textSecondary,
                            fontWeight: FontWeight.w600,
                            fontSize: 11,
                          ),
                        ),
                      ],
                    ),
                    // Drill-down: row tap toggles the filter, this arrow
                    // opens the transactions for just this category.
                    const SizedBox(width: 4),
                    InkWell(
                      onTap: () {
                        HapticFeedback.selectionClick();
                        _openTransactions(category.ids);
                      },
                      borderRadius: BorderRadius.circular(20),
                      child: Padding(
                        padding: const EdgeInsets.all(6),
                        child: Icon(
                          Icons.chevron_right_rounded,
                          size: 20,
                          color: (isSelected ? color : context.textSecondary)
                              .withValues(alpha: 0.8),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ],
    );
  }

  String get _previousMonthName => DateFormat('MMM').format(
      DateTime(widget.currentMonth.year, widget.currentMonth.month - 1));

  /// How a category moved since the month before, e.g. "↑ $60 vs Nov".
  Widget _buildChange(CategoryAmount category) {
    final previous = widget.previousAmounts[category.id] ?? 0;
    final delta = category.amount - previous;
    // Under half a unit would print as a change of 0.
    final same = delta.abs() < 0.5;
    final up = delta > 0;
    final text = previous <= 0
        ? 'None in $_previousMonthName'
        : same
            ? 'Same as $_previousMonthName'
            : '${UtilityFunction.formatMoney(delta.abs())} vs $_previousMonthName';
    final color = previous <= 0 || same
        ? context.textSecondary
        : up
            ? AppColors.negative
            : AppColors.positive;

    return Row(
      children: [
        if (previous > 0 && !same)
          Icon(
            up ? Icons.arrow_upward : Icons.arrow_downward,
            size: 12,
            color: color,
            semanticLabel: up ? 'Up' : 'Down',
          ),
        if (previous > 0 && !same) const SizedBox(width: 2),
        Flexible(
          child: Text(
            text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTextStyles.bodySmall.copyWith(
              color: color,
              fontWeight: FontWeight.w600,
              fontSize: 11,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildEmptyState(BuildContext context) {
    return Container(
      key: const ValueKey('category-chart-empty'),
      height: context.chartHeight(fraction: 0.3, min: 200, max: 300),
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
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Icon(
            Icons.pie_chart_outline,
            size: 48,
            color: context.textSecondary.withValues(alpha: 0.4),
          ),
          const SizedBox(height: 12),
          Text(
            widget.categories.isEmpty
                ? 'No spending this month'
                : 'No categories selected',
            style: AppTextStyles.bodyMedium.copyWith(
              color: context.textSecondary,
              fontWeight: FontWeight.w600,
            ),
          ),
          if (widget.categories.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              'Tick a category below to see it here',
              style: AppTextStyles.caption.copyWith(
                color: context.textSecondary.withValues(alpha: 0.7),
                fontSize: 12,
              ),
            ),
          ],
        ],
      ),
    );
  }

  // Uses a Dummy Section to simulate "Sweeping" animation
  // Donut geometry — scaled to the chart box so the ring never overflows on
  // narrow phones and fills the space properly on tablets. The available box
  // is the smaller of the chart height and the card's inner width.
  double get _donutExtent {
    final size = MediaQuery.sizeOf(context);
    final chartBox = context.chartHeight(fraction: 0.36, min: 240, max: 360);
    final widthBox = size.width - 80; // card + page horizontal padding
    return math.min(chartBox, widthBox);
  }

  double get _centerSpaceRadius => (_donutExtent * 0.245).clamp(48.0, 90.0);
  double get _sectionRadius => (_donutExtent * 0.167).clamp(34.0, 62.0);
  double get _sectionRadiusTouched => _sectionRadius * 1.16;

  /// Null opens every category.
  void _openTransactions(Set<int>? categoryIds) {
    AllTransactionsScreen.openMonth(context, widget.currentMonth,
            categoryIds: categoryIds)
        .then((_) {
      if (mounted) setState(() => _touchedIndex = null);
    });
  }

  List<PieChartSectionData> _buildPieChartSections(
      List<CategoryAmount> categories) {
    // 1. Calculate total for visible slices
    final totalVisible = categories.fold(0.0, (sum, cat) => sum + cat.amount);

    if (totalVisible <= 0) {
      return [
        PieChartSectionData(
          color: Colors.transparent,
          value: 100,
          radius: _sectionRadius,
          showTitle: false,
        ),
      ];
    }

    final sections = <PieChartSectionData>[];
    final anim = _animation.value;

    // 2. Add real visible sections
    // They maintain relative proportions but scale with animation
    for (int i = 0; i < categories.length; i++) {
      final cat = categories[i];
      final isTouched = _touchedIndex == i;
      final radius = isTouched ? _sectionRadiusTouched : _sectionRadius; // Larger touch feedback
      final percentage =
          totalVisible > 0 ? (cat.amount / totalVisible * 100) : 0.0;

      final color = cat.color;

      sections.add(PieChartSectionData(
        color: color,
        value: cat.amount,
        radius: radius,
        // Percentage sits inside the slice; label slices down to 3%.
        showTitle: percentage >= 3,
        // Name only where the slice is wide enough to hold it; smaller
        // slices keep the % alone and are identified by the list below.
        title: percentage >= 15 && cat.name.length <= 8
            ? '${cat.name}\n${percentage.toStringAsFixed(1)}%'
            : percentage < 10
                ? '${percentage.round()}%'
                : '${percentage.toStringAsFixed(1)}%',
        titlePositionPercentageOffset: 0.5,
        titleStyle: AppTextStyles.bodySmall.copyWith(
          color: onSliceColor(color),
          fontWeight: FontWeight.bold,
          fontSize: isTouched ? 16 : 13, // Larger text when touched
          shadows: isTouched
              ? [
                  const Shadow(
                    color: Colors.black26,
                    blurRadius: 4,
                    offset: Offset(0, 1),
                  )
                ]
              : null,
        ),
        // Category icon floats just outside the ring for major slices, and
        // enlarges on touch. Offset 1.35 keeps it clear of the in-slice %.
        badgeWidget: cat.id == otherSliceId
            ? (anim >= 0.99
                ? OtherSliceLabel(
                    text: cat.name,
                    color: color,
                    onTap: () => _openTransactions(cat.ids),
                  )
                : null)
            : (isTouched || (anim >= 0.99 && percentage.round() >= 6))
            ? _buildBadge(cat.icon, color, large: isTouched)
            : null,
        badgePositionPercentageOffset: 1.35,
      ));
    }

    // 3. Add Dummy section
    // As anim goes 0->1, dummy goes 100%->0% of chart
    if (anim < 1.0 && anim > 0.0) {
      final dummyVal = totalVisible * (1.0 - anim) / anim;
      sections.add(PieChartSectionData(
        color: Colors.transparent,
        value: dummyVal,
        radius: _sectionRadius,
        showTitle: false,
      ));
    } else if (anim <= 0.0) {
      return [
        PieChartSectionData(
          color: Colors.transparent,
          value: 100,
          radius: _sectionRadius,
          showTitle: false,
        ),
      ];
    }

    return sections;
  }

  /// Circular category icon that floats on the donut ring, ringed and
  /// glowing in the slice's colour so it reads as belonging to that wedge.
  Widget _buildBadge(String iconPath, Color color, {bool large = false}) {
    final double size = large ? 40 : 32;
    final double iconSize = large ? 20 : 16;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeOut,
      width: size,
      height: size,
      padding: EdgeInsets.all(large ? 8 : 6),
      decoration: BoxDecoration(
        color: context.appSurface,
        shape: BoxShape.circle,
        border: Border.all(color: color, width: 2),
        boxShadow: [
          BoxShadow(
            color: color.withValues(alpha: 0.4),
            blurRadius: large ? 12 : 7,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Image.asset(
        iconPath,
        width: iconSize,
        height: iconSize,
        fit: BoxFit.contain,
        errorBuilder: (context, error, stackTrace) =>
            Icon(Icons.category, size: iconSize, color: color),
      ),
    );
  }


}

