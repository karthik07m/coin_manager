import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../db/transaction_db_helper.dart';
import '../models/transaction.dart';
import '../providers/account_provider.dart';
import '../providers/category_provider.dart';
import '../providers/transaction_provider.dart';
import '../screens/all_transactions_screen.dart';
import '../utilities/constants.dart';
import '../utilities/theme_helper.dart';
import 'transaction_item.dart';

/// The latest five transactions up to the end of [month]. Older months fill in
/// when it has fewer, so the 1st of a month doesn't start out blank.
class RecentTransactionsWidget extends StatefulWidget {
  final DateTime month;

  const RecentTransactionsWidget({super.key, required this.month});

  @override
  State<RecentTransactionsWidget> createState() =>
      _RecentTransactionsWidgetState();
}

class _RecentTransactionsWidgetState extends State<RecentTransactionsWidget> {
  TransactionProvider? _provider;
  List<Transaction>? _recent; // null until the first load
  int _loads = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // The provider only holds the month on screen, but it notifies after every
    // add, edit, delete and sync, once the database is up to date.
    final provider = Provider.of<TransactionProvider>(context, listen: false);
    if (provider == _provider) return;
    _provider?.removeListener(_load);
    _provider = provider..addListener(_load);
    _load();
  }

  @override
  void didUpdateWidget(RecentTransactionsWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.month != widget.month) _load();
  }

  @override
  void dispose() {
    _provider?.removeListener(_load);
    super.dispose();
  }

  bool get _isCurrentMonth =>
      DateUtils.isSameMonth(widget.month, DateTime.now());

  Future<void> _load() async {
    final load = ++_loads;
    final now = DateTime.now();
    final rows = await TransactionDBHelper().getLatestTransactions(
      // Nothing dated after today: upcoming bills have their own section.
      before: _isCurrentMonth
          ? DateTime(now.year, now.month, now.day + 1)
          : DateTime(widget.month.year, widget.month.month + 1),
      limit: 5,
    );
    // Only the newest request counts if several overlap.
    if (mounted && load == _loads) setState(() => _recent = rows);
  }

  void _seeAll() {
    if (_isCurrentMonth) {
      Navigator.of(context).pushNamed(AllTransactionsScreen.routeName);
    } else {
      AllTransactionsScreen.openMonth(context, widget.month);
    }
  }

  @override
  Widget build(BuildContext context) {
    final categories = context.watch<CategoryProvider>();
    // Rows show their account's name and currency, which may load later.
    context.watch<AccountProvider>();
    final recent = _recent;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            // Same treatment as the "Accounts" header above it, so the
            // home screen has one section-title style, not two.
            Text(
              'Recent transactions',
              style: AppTextStyles.sectionTitle.copyWith(
                color: context.textSecondary,
              ),
            ),
            TextButton(
              onPressed: _seeAll,
              child: Text(
                'See All',
                style: AppTextStyles.caption.copyWith(
                  color: context.appAccentText,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
        if (recent != null && recent.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(
                vertical: AppDimensions.spacing16),
            child: Center(
              child: Text(
                'No transactions yet',
                style: AppTextStyles.bodySmall
                    .copyWith(color: context.textSecondary),
              ),
            ),
          )
        // Until categories load, every row would say "Unknown Category".
        else if (recent != null && categories.categories.isNotEmpty)
          for (final transaction in recent)
            TransactionItem(
              transaction,
              categories.categoryMap[transaction.categoryId],
              key: ValueKey(transaction.id),
              standalone: true,
            ),
      ],
    );
  }
}
