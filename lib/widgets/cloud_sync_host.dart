import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../providers/account_provider.dart';
import '../providers/category_provider.dart';
import '../providers/debt_provider.dart';
import '../providers/goal_provider.dart';
import '../providers/monthly_budget_provider.dart';
import '../providers/settings_provider.dart';
import '../providers/transaction_provider.dart';
import '../services/cloud_sync_service.dart';

/// Runs cloud sync while the app is open (on start, on resume, then every
/// few seconds) and reloads the providers when another device's changes
/// arrive.
class CloudSyncHost extends StatefulWidget {
  const CloudSyncHost({super.key, required this.child});
  final Widget child;

  @override
  State<CloudSyncHost> createState() => _CloudSyncHostState();
}

class _CloudSyncHostState extends State<CloudSyncHost>
    with WidgetsBindingObserver {
  static const _interval = Duration(seconds: 15);
  final _sync = CloudSyncService.instance;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _sync.onRemoteChange = _reload;
    _sync.addListener(_onSyncState);
    _sync.load().then((_) => _start());
  }

  /// Starts ticking on sign-in, stops on sign-out.
  void _onSyncState() {
    if (_sync.signedIn != (_timer != null)) _start();
  }

  void _start() {
    _timer?.cancel();
    _timer = null;
    if (!_sync.signedIn) return; // no idle wake-ups for people not syncing
    // Timer first: sync() notifies listeners, which lands in _onSyncState.
    _timer = Timer.periodic(_interval, (_) => _sync.sync());
    _sync.sync();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _start();
    } else if (state == AppLifecycleState.paused) {
      _timer?.cancel();
      _sync.sync(); // push what was just entered before the app sleeps
    }
  }

  Future<void> _reload() async {
    if (!mounted) return;
    final ctx = context;
    await ctx.read<SettingsProvider>().reload();
    if (!ctx.mounted) return;
    await Future.wait([
      ctx.read<AccountProvider>().loadAccounts(),
      ctx.read<CategoryProvider>().fetchAllCategories(),
      ctx.read<TransactionProvider>().reload(),
      ctx.read<MonthlyBudgetProvider>().reload(),
      ctx.read<DebtProvider>().loadDebtsFromDB(),
      ctx.read<GoalProvider>().loadGoalsFromDB(),
    ]);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _sync.removeListener(_onSyncState);
    _timer?.cancel();
    _sync.onRemoteChange = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
