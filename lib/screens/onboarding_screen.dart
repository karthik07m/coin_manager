import 'package:flutter/foundation.dart' show kIsWeb;
import 'cloud_sync_screen.dart';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_staggered_animations/flutter_staggered_animations.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../providers/settings_provider.dart';
import '../utilities/id_generator.dart';
import '../providers/monthly_budget_provider.dart';
import '../providers/category_provider.dart';
import '../providers/transaction_provider.dart';
import '../models/account.dart';
import '../models/transaction.dart';
import '../providers/account_provider.dart';
import '../widgets/calculator_field.dart';
import '../utilities/constants.dart';
import '../utilities/budget_rules.dart';
import '../utilities/budget_period.dart';
import '../utilities/functions.dart';
import '../services/notification_service.dart';
import '../utilities/responsive.dart';

class OnboardingScreen extends StatefulWidget {
  static const routeName = '/onboarding';

  const OnboardingScreen({super.key});

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen>
    with TickerProviderStateMixin {
  static const int _pageCount = 5;

  final PageController _pageController = PageController();
  final TextEditingController _incomeController = TextEditingController();
  final TextEditingController _searchController = TextEditingController();

  int _currentPage = 0;
  bool _recurIncome = false;
  int _selectedIncomeDay = 1; // Day of month for recurring income
  double _savingsPercentage = 20.0; // Default 20% savings
  Map<String, double> _budgetAllocation = {};
  bool _isCompleting = false;

  bool _addThisMonth = true;
  int? _incomeAccountId; // null until the user picks one

  // The phone's region decides the starting currency, listed first.
  final AppCurrency _regionCurrency = currencyForCountry(
      WidgetsBinding.instance.platformDispatcher.locale.countryCode);
  late AppCurrency _currency = _regionCurrency;
  late final List<AppCurrency> _currencies = [
    _regionCurrency,
    ...appCurrencies.where((c) => c != _regionCurrency),
  ];

  List<AppCurrency> get _filteredCurrencies {
    if (_searchController.text.isEmpty) return _currencies;
    return _currencies.where((currency) {
      final query = _searchController.text.toLowerCase();
      return currency.code.toLowerCase().contains(query) ||
          currency.name.toLowerCase().contains(query);
    }).toList();
  }

  BudgetRule get _selectedBudgetRule =>
      _currency.code == 'INR' ? indianBudgetRule : budgetRules.first;

  double get _income =>
      double.tryParse(_incomeController.text.replaceAll(',', '')) ?? 0.0;

  /// Income is optional: without it there is no savings step, no budget and
  /// no income entry.
  bool get _hasIncome => _income > 0;

  /// Where pay lands: the user's pick, else a bank account, else the default.
  Account? _incomeAccount(AccountProvider provider) {
    final accounts = provider.accounts;
    return accounts.where((a) => a.id == _incomeAccountId).firstOrNull ??
        accounts.where((a) => a.type == AccountType.checking).firstOrNull ??
        provider.defaultAccount;
  }

  /// Date of the income entry setup creates, or null when it creates none.
  DateTime? get _incomeDate {
    if (!_hasIncome) return null;
    final now = DateTime.now();
    if (!_recurIncome) return _addThisMonth ? now : null;
    return UtilityFunction.withTimeOf(
        DateTime(now.year, now.month + (_addThisMonth ? 0 : 1),
            _selectedIncomeDay),
        now);
  }

  late AnimationController _fadeController;
  late Animation<double> _fadeAnimation;
  late AnimationController _pulseController;
  late AnimationController _celebrateController;

  @override
  void initState() {
    super.initState();
    _fadeController = AnimationController(
      duration: const Duration(milliseconds: 600),
      vsync: this,
    );
    _fadeAnimation = CurvedAnimation(
      parent: _fadeController,
      curve: Curves.easeInOut,
    );
    _fadeController.forward();

    // Gentle breathing animation for the welcome icon.
    _pulseController = AnimationController(
      duration: const Duration(milliseconds: 1800),
      vsync: this,
    )..repeat(reverse: true);

    // Drives the confetti + check mark on the final page.
    _celebrateController = AnimationController(
      duration: const Duration(milliseconds: 1400),
      vsync: this,
    );

    Provider.of<AccountProvider>(context, listen: false).loadAccounts();
    _searchController.addListener(() => setState(() {}));
    // Live-update the Continue button and money math as income is typed.
    _incomeController.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _pageController.dispose();
    _incomeController.dispose();
    _searchController.dispose();
    _fadeController.dispose();
    _pulseController.dispose();
    _celebrateController.dispose();
    super.dispose();
  }

  void _goToPage(int page) {
    setState(() {
      _fadeController.reset();
    });
    _pageController.animateToPage(
      page,
      duration: const Duration(milliseconds: 400),
      curve: Curves.easeOutCubic,
    );
    _fadeController.forward();
    if (page == _pageCount - 1) {
      _celebrateController.forward(from: 0);
    }
  }

  void _nextPage() {
    if (_currentPage < _pageCount - 1) {
      HapticFeedback.selectionClick();
      // Savings is a share of income, so skipping income skips it too.
      _goToPage(_currentPage + (_currentPage == 2 && !_hasIncome ? 2 : 1));
    }
  }

  void _previousPage() {
    if (_currentPage > 0) {
      HapticFeedback.selectionClick();
      _goToPage(_currentPage - (_currentPage == 4 && !_hasIncome ? 2 : 1));
    }
  }

  void _selectCurrency(AppCurrency currency) {
    HapticFeedback.selectionClick();
    setState(() {
      _currency = currency;
    });
    // Auto-advance shortly after picking — one less tap.
    Future.delayed(const Duration(milliseconds: 350), () {
      if (mounted && _currentPage == 1) {
        _goToPage(2);
      }
    });
  }

  ({String emoji, String label}) get _savingsPersona {
    final p = _savingsPercentage;
    if (p == 0) return (emoji: '🌱', label: 'Every journey starts somewhere');
    if (p < 10) return (emoji: '🌱', label: 'Small steps still count');
    if (p < 20) return (emoji: '👍', label: 'Solid and steady');
    if (p < 30) return (emoji: '💪', label: 'Smart saver');
    if (p < 40) return (emoji: '🔥', label: 'Impressive discipline');
    return (emoji: '🚀', label: 'Super saver mode');
  }

  Future<void> _calculateAllocation() async {
    final income = _income;
    final budget = income * (1 - _savingsPercentage / 100);
    final categoryProvider =
        Provider.of<CategoryProvider>(context, listen: false);

    await categoryProvider.fetchAllCategories();
    final categoryNames = categoryProvider.categories
        .where((cat) => cat.isExpense)
        .map((cat) => cat.name)
        .toList();

    setState(() {
      // Rounded to cents against the budget, so the categories add up to
      // exactly the budget instead of a few paise over it.
      _budgetAllocation = roundAllocationToTotal(
        calculateBudgetAllocation(
          totalBudget: budget,
          rule: _selectedBudgetRule,
          categoryNames: categoryNames,
        ),
        budget,
      );
    });
  }

  Future<void> _completeOnboarding() async {
    if (_isCompleting) return;
    final income = _income;

    setState(() => _isCompleting = true);
    HapticFeedback.mediumImpact();

    // Calculate budget based on savings percentage
    final budget = income * (1 - _savingsPercentage / 100);

    final settingsProvider =
        Provider.of<SettingsProvider>(context, listen: false);
    final transactionProvider =
        Provider.of<TransactionProvider>(context, listen: false);
    final monthlyBudgetProvider =
        Provider.of<MonthlyBudgetProvider>(context, listen: false);
    final accountProvider =
        Provider.of<AccountProvider>(context, listen: false);
    final incomeDate = _incomeDate;

    // Save currency to settings
    await settingsProvider.setCurrency(
        _currency.code, _currency.symbol);

    if (incomeDate != null) {
      if (!accountProvider.isLoaded) await accountProvider.loadAccounts();
      // A normal recurring entry, so it lands on the chosen day and can be
      // edited or stopped from Settings > Recurring.
      await transactionProvider.addTransaction(Transaction.createNew(
        id: newId(),
        amount: income,
        categoryId: defaultIncomeCat,
        accountId: _incomeAccount(accountProvider)?.id ?? 1,
        title: 'Monthly Income',
        date: incomeDate,
        isExpense: false,
        isRecurring: _recurIncome,
      ));
    }

    if (_hasIncome) {
      // Apply budget to current month
      final currentMonth = BudgetPeriod.keyFor(DateTime.now());
      await monthlyBudgetProvider.setTotalBudget(currentMonth, budget);

      // Apply category allocations
      await _calculateAllocation();
      for (var entry in _budgetAllocation.entries) {
        await monthlyBudgetProvider.setBudget(
            entry.key, currentMonth, entry.value);
      }
    }

    // Ask for notification permissions
    await _askForNotifications();

    // Save to settings
    await settingsProvider.completeOnboarding(
      income: income,
      budget: budget,
      budgetRule: _selectedBudgetRule.name,
      // The recurring entry above covers this; the flag would add a second.
      recurIncome: false,
      recurBudget: true, // Always apply budget monthly
      incomeDay: _selectedIncomeDay,
    );

    if (!mounted) return;

    if (!mounted) return;
    Navigator.of(context).pushReplacementNamed('/');
  }

  Future<void> _askForNotifications() async {
    if (kIsWeb) return; // browsers get no reminders from this app
    final bool? shouldRequest = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: Theme.of(ctx)
                    .colorScheme
                    .primary
                    .withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(Icons.notifications_active,
                  color: Theme.of(ctx).colorScheme.primary),
            ),
            const SizedBox(width: 12),
            const Text(
              'Stay on Track',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
          ],
        ),
        content: const Text(
          'Enable notifications to get daily reminders to log your expenses. This helps you stay consistent with your budget!',
          style: TextStyle(fontSize: 16, color: Colors.black87),
        ),
        actionsPadding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(
              'Maybe Later',
              style: TextStyle(
                color: Colors.black.withValues(alpha: 0.5),
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: ElevatedButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.primary,
              foregroundColor: Theme.of(context).colorScheme.onPrimary,
              elevation: 0,
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12)),
            ),
            child: const Text('Enable Notifications'),
          ),
        ],
      ),
    );

    if (shouldRequest == true && mounted) {
      final notificationService = NotificationService();
      await notificationService.requestPermissions();
      // Schedule default daily reminder at 7pm
      await notificationService.scheduleDailyReminder(hour: 19, minute: 0);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              Color(0xFF1a1a2e),
              Color(0xFF16213e),
              Color(0xFF0f3460),
            ],
          ),
        ),
        child: SafeArea(
          child: context.constrainedContent(Column(
            children: [
              // Progress Indicator + Skip
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 16, 8, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Row(
                        children: List.generate(_pageCount, (index) {
                          final isActive = index <= _currentPage;
                          final isCurrent = index == _currentPage;
                          return Expanded(
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 300),
                              curve: Curves.easeInOut,
                              height: isCurrent ? 8 : 6,
                              margin: const EdgeInsets.symmetric(horizontal: 4),
                              decoration: BoxDecoration(
                                gradient: isActive
                                    ? LinearGradient(
                                        colors: [
                                          Theme.of(context).colorScheme.primary,
                                          Theme.of(context)
                                              .colorScheme
                                              .primary
                                              .withValues(alpha: 0.7),
                                        ],
                                      )
                                    : null,
                                color: isActive
                                    ? null
                                    : Colors.white.withValues(alpha: 0.2),
                                borderRadius: BorderRadius.circular(4),
                                boxShadow: isCurrent
                                    ? [
                                        BoxShadow(
                                          color: Theme.of(context)
                                              .colorScheme
                                              .primary
                                              .withValues(alpha: 0.5),
                                          blurRadius: 8,
                                          spreadRadius: 1,
                                        )
                                      ]
                                    : null,
                              ),
                            ),
                          );
                        }),
                      ),
                    ),
                    const SizedBox(width: 48),
                  ],
                ),
              ),

              // Step label
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text(
                  'Step ${_currentPage + 1} of $_pageCount',
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.4),
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 1.2,
                  ),
                ),
              ),

              // Page View
              Expanded(
                child: PageView(
                  controller: _pageController,
                  physics: const NeverScrollableScrollPhysics(),
                  onPageChanged: (page) {
                    setState(() {
                      _currentPage = page;
                    });
                  },
                  children: [
                    _buildWelcomePage(),
                    _buildCurrencyPage(),
                    _buildIncomePage(),
                    _buildSavingsGoalPage(),
                    _buildReadyPage(),
                  ],
                ),
              ),

              // Navigation Buttons
              Padding(
                padding: const EdgeInsets.all(24),
                child: Row(
                  children: [
                    if (_currentPage > 0 && !_isCompleting)
                      TextButton.icon(
                        onPressed: _previousPage,
                        icon: Icon(Icons.arrow_back,
                            color: Colors.white.withValues(alpha: 0.8)),
                        label: Text(
                          'Back',
                          style: TextStyle(
                              color: Colors.white.withValues(alpha: 0.8)),
                        ),
                      ),
                    const Spacer(),
                    ElevatedButton(
                      onPressed: _isCompleting
                          ? null
                          : (_currentPage == _pageCount - 1
                              ? _completeOnboarding
                              : _nextPage),
                      style: ElevatedButton.styleFrom(
                        elevation: 8,
                        shadowColor: Theme.of(context)
                            .colorScheme
                            .primary
                            .withValues(alpha: 0.5),
                        backgroundColor:
                            Theme.of(context).colorScheme.primary,
                        foregroundColor:
                            Theme.of(context).colorScheme.onPrimary,
                        padding: const EdgeInsets.symmetric(
                            horizontal: 40, vertical: 16),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(30),
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (_isCompleting) ...[
                            SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                valueColor: AlwaysStoppedAnimation<Color>(
                                  Theme.of(context).colorScheme.onPrimary,
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Text(
                              'Setting up...',
                              style: AppTextStyles.button.copyWith(
                                color:
                                    Theme.of(context).colorScheme.onPrimary,
                              ),
                            ),
                          ] else ...[
                            Text(
                              _currentPage == _pageCount - 1
                                  ? "Let's go!"
                                  : _currentPage == 2 && !_hasIncome
                                      ? 'Skip'
                                      : 'Continue',
                              style: AppTextStyles.button.copyWith(
                                color:
                                    Theme.of(context).colorScheme.onPrimary,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Icon(
                              _currentPage == _pageCount - 1
                                  ? Icons.rocket_launch_rounded
                                  : Icons.arrow_forward,
                              size: 20,
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          )),
        ),
      ),
    );
  }

  Widget _buildWelcomePage() {
    return FadeTransition(
      opacity: _fadeAnimation,
      // A plain top-down Column (no forced full-height centering) so short
      // content doesn't get stretched with dead space, and on the shortest
      // phones it simply scrolls instead of clipping behind the nav bar.
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(28, 8, 28, 8),
        child: AnimationLimiter(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: AnimationConfiguration.toStaggeredList(
              duration: const Duration(milliseconds: 450),
              childAnimationBuilder: (widget) => SlideAnimation(
                verticalOffset: 30,
                child: FadeInAnimation(child: widget),
              ),
              children: [
                ScaleTransition(
                  scale: Tween<double>(begin: 0.98, end: 1.02).animate(
                    CurvedAnimation(
                      parent: _pulseController,
                      curve: Curves.easeInOut,
                    ),
                  ),
                  child: Container(
                    padding: const EdgeInsets.all(3),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(26),
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.08),
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: Theme.of(context)
                              .colorScheme
                              .primary
                              .withValues(alpha: 0.3),
                          blurRadius: 28,
                          spreadRadius: 1,
                        ),
                      ],
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(23),
                      child: Image.asset(
                        'assets/app_icon/coinly_android_icon_1024.png',
                        width: 72,
                        height: 72,
                        fit: BoxFit.cover,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 18),
                Text(
                  'Welcome to',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 14,
                    color: Colors.white.withValues(alpha: 0.55),
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 6),
                const Text(
                  'Coinly',
                  style: TextStyle(
                    fontSize: 38,
                    fontWeight: FontWeight.w800,
                    color: Colors.white,
                    letterSpacing: -0.5,
                    height: 1.0,
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 8),
                Text(
                  'Your smart financial companion',
                  style: TextStyle(
                    fontSize: 15,
                    color: Colors.white.withValues(alpha: 0.6),
                    fontWeight: FontWeight.w500,
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 14),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                  decoration: BoxDecoration(
                    color: Theme.of(context)
                        .colorScheme
                        .primary
                        .withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.bolt_rounded,
                          size: 15,
                          color: Theme.of(context).colorScheme.primary),
                      const SizedBox(width: 5),
                      Text(
                        'Setup takes under a minute',
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.primary,
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 22),
                _buildFeature(Icons.insights, 'Smart expense tracking'),
                const SizedBox(height: 10),
                _buildFeature(Icons.pie_chart, 'Visual spending insights'),
                const SizedBox(height: 10),
                _buildFeature(Icons.savings, 'Achieve savings goals'),
                const SizedBox(height: 16),
                TextButton.icon(
                  onPressed: () => Navigator.pushNamed(
                      context, CloudSyncScreen.routeName),
                  icon: const Icon(Icons.cloud_sync_outlined),
                  label: const Text('Already use Coinly? Sign in to sync'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildFeature(IconData icon, String text) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.05),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.white.withValues(alpha: 0.1)),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(9),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [
                  Theme.of(context).colorScheme.primary,
                  Theme.of(context).colorScheme.primary.withValues(alpha: 0.7),
                ],
              ),
              borderRadius: BorderRadius.circular(11),
            ),
            child: Icon(icon, color: Colors.white, size: 20),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Text(
              text,
              style: const TextStyle(
                fontSize: 15,
                color: Colors.white,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCurrencyPage() {
    return FadeTransition(
      opacity: _fadeAnimation,
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: 4),
            const Text(
              'Select Currency 💱',
              style: TextStyle(
                fontSize: 32,
                fontWeight: FontWeight.bold,
                color: Colors.white,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Tap one — we\'ll move you right along',
              style: TextStyle(
                fontSize: 16,
                color: Colors.white.withValues(alpha: 0.7),
              ),
            ),
            const SizedBox(height: 24),
            // Search Bar
            Container(
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: Colors.white.withValues(alpha: 0.2)),
              ),
              child: TextField(
                controller: _searchController,
                style: const TextStyle(color: Colors.white),
                decoration: InputDecoration(
                  hintText: 'Search currency...',
                  hintStyle:
                      TextStyle(color: Colors.white.withValues(alpha: 0.5)),
                  prefixIcon: Icon(Icons.search,
                      color: Colors.white.withValues(alpha: 0.5)),
                  border: InputBorder.none,
                  contentPadding: const EdgeInsets.all(16),
                ),
              ),
            ),
            const SizedBox(height: 16),
            Expanded(
              child: AnimationLimiter(
                child: ListView.builder(
                  itemCount: _filteredCurrencies.length,
                  itemBuilder: (context, index) {
                    final currency = _filteredCurrencies[index];
                    final isSelected = _currency == currency;
                    return AnimationConfiguration.staggeredList(
                      position: index,
                      duration: const Duration(milliseconds: 350),
                      child: SlideAnimation(
                        verticalOffset: 30,
                        child: FadeInAnimation(
                          child: Padding(
                            padding: const EdgeInsets.only(bottom: 12),
                            child: ListTile(
                              onTap: () => _selectCurrency(currency),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(16),
                                side: isSelected
                                    ? BorderSide(
                                        color: Theme.of(context)
                                            .colorScheme
                                            .primary,
                                        width: 1.5,
                                      )
                                    : BorderSide.none,
                              ),
                              tileColor: isSelected
                                  ? Theme.of(context)
                                      .colorScheme
                                      .primary
                                      .withValues(alpha: 0.2)
                                  : Colors.white.withValues(alpha: 0.05),
                              contentPadding: const EdgeInsets.symmetric(
                                  horizontal: 16, vertical: 8),
                              leading: Container(
                                width: 48,
                                height: 48,
                                decoration: BoxDecoration(
                                  gradient: isSelected
                                      ? LinearGradient(
                                          colors: [
                                            Theme.of(context)
                                                .colorScheme
                                                .primary,
                                            Theme.of(context)
                                                .colorScheme
                                                .primary
                                                .withValues(alpha: 0.7),
                                          ],
                                        )
                                      : null,
                                  color: isSelected
                                      ? null
                                      : Colors.white.withValues(alpha: 0.1),
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Center(
                                  child: Text(
                                    currency.flag,
                                    style: const TextStyle(fontSize: 26),
                                  ),
                                ),
                              ),
                              title: Text(
                                '${currency.code}  ·  ${currency.symbol}',
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.bold,
                                  fontSize: 18,
                                ),
                              ),
                              subtitle: Text(
                                currency.name,
                                style: TextStyle(
                                  color: Colors.white.withValues(alpha: 0.6),
                                  fontSize: 14,
                                ),
                              ),
                              trailing: isSelected
                                  ? Icon(Icons.check_circle,
                                      color:
                                          Theme.of(context).colorScheme.primary,
                                      size: 28)
                                  : null,
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildIncomePage() {
    final income = _income;
    final perDay = income / 30;
    final accountProvider = context.watch<AccountProvider>();

    return FadeTransition(
      opacity: _fadeAnimation,
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(32),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: 4),
            const Text(
              'Monthly Income 💰',
              style: TextStyle(
                fontSize: 32,
                fontWeight: FontWeight.bold,
                color: Colors.white,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'How much do you earn each month?',
              style: TextStyle(
                fontSize: 16,
                color: Colors.white.withValues(alpha: 0.7),
              ),
            ),
            const SizedBox(height: 24),
            CalculatorTextFormField(
              controller: _incomeController,
              currencySymbol: _currency.symbol,
            ),
            const SizedBox(height: 12),
            // Live feedback: nudge until valid, fun fact once entered.
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 300),
              child: income > 0
                  ? Container(
                      key: const ValueKey('income_fact'),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 10),
                      decoration: BoxDecoration(
                        color: Theme.of(context)
                            .colorScheme
                            .primary
                            .withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        '✨ That\'s about ${UtilityFunction.formatMoney(perDay, symbol: _currency.symbol, currencyCode: _currency.code)} a day to work with',
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.primary,
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    )
                  : Padding(
                      key: const ValueKey('income_hint'),
                      padding: const EdgeInsets.only(left: 4),
                      child: Text(
                        'Optional. Used to suggest a monthly budget.',
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.45),
                          fontSize: 13,
                        ),
                      ),
                    ),
            ),
            if (_hasIncome) ...[
              const SizedBox(height: 24),
              Text(
                'Paid into',
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.7),
                  fontSize: 14,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                children: [
                  for (final a
                      in accountProvider.accounts.where((a) => !a.isLiability))
                    ChoiceChip(
                      label: Text(a.name),
                      selected: a == _incomeAccount(accountProvider),
                      onSelected: (_) =>
                          setState(() => _incomeAccountId = a.id),
                    ),
                ],
              ),
              const SizedBox(height: 16),
              _buildSwitchCard(
                icon: Icons.add_card,
                title: 'Add this month\'s income',
                subtitle: 'Shows what you have left to spend',
                value: _addThisMonth,
                onChanged: (val) => setState(() => _addThisMonth = val),
              ),
              const SizedBox(height: 12),
              _buildSwitchCard(
                icon: Icons.repeat,
                title: 'Add it every month',
                subtitle: 'Change or stop it in Settings > Recurring',
                value: _recurIncome,
                onChanged: (val) => setState(() => _recurIncome = val),
              ),
            ],

            // Income Day Selector (shown when recurring is enabled)
            if (_hasIncome && _recurIncome) ...[
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: Theme.of(context)
                      .colorScheme
                      .primary
                      .withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: Theme.of(context)
                        .colorScheme
                        .primary
                        .withValues(alpha: 0.3),
                  ),
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.calendar_today,
                      color: Theme.of(context).colorScheme.primary,
                      size: 24,
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Income Day',
                            style: TextStyle(
                              color: Colors.white.withValues(alpha: 0.9),
                              fontSize: 16,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Day of month to receive income',
                            style: TextStyle(
                              color: Colors.white.withValues(alpha: 0.6),
                              fontSize: 14,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 16),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 16, vertical: 8),
                      decoration: BoxDecoration(
                        color: Theme.of(context).colorScheme.surface,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: Theme.of(context)
                              .colorScheme
                              .primary
                              .withValues(alpha: 0.3),
                        ),
                      ),
                      child: DropdownButton<int>(
                        value: _selectedIncomeDay,
                        underline: const SizedBox(),
                        dropdownColor: Theme.of(context).colorScheme.surface,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.primary,
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                        ),
                        items: List.generate(28, (index) {
                          final day = index + 1;
                          return DropdownMenuItem(
                            value: day,
                            child: Text('Day $day'),
                          );
                        }),
                        onChanged: (day) {
                          setState(() {
                            _selectedIncomeDay = day!;
                          });
                        },
                      ),
                    ),
                  ],
                ),
              ),
            ],

            const SizedBox(height: 40),
          ],
        ),
      ),
    );
  }

  Widget _buildSwitchCard({
    required IconData icon,
    required String title,
    required String subtitle,
    required bool value,
    required ValueChanged<bool> onChanged,
  }) {
    final primary = Theme.of(context).colorScheme.primary;
    return Material(
      color: Colors.white.withValues(alpha: 0.05),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: Colors.white.withValues(alpha: 0.1)),
      ),
      clipBehavior: Clip.antiAlias,
      child: SwitchListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        secondary: Icon(icon, color: value ? primary : Colors.white),
        title: Text(
          title,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 16,
            fontWeight: FontWeight.w600,
          ),
        ),
        subtitle: Text(
          subtitle,
          style: TextStyle(
            color: Colors.white.withValues(alpha: 0.6),
            fontSize: 14,
          ),
        ),
        value: value,
        onChanged: (val) {
          HapticFeedback.selectionClick();
          onChanged(val);
        },
      ),
    );
  }

  Widget _buildSavingsGoalPage() {
    final income = _income;
    final savingsAmount = income * (_savingsPercentage / 100);
    final budgetAmount = income - savingsAmount;
    final persona = _savingsPersona;

    return FadeTransition(
      opacity: _fadeAnimation,
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(32),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: 4),
            const Text(
              'Savings Goal 🎯',
              style: TextStyle(
                fontSize: 32,
                fontWeight: FontWeight.bold,
                color: Colors.white,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Drag the slider — watch your plan take shape',
              style: TextStyle(
                fontSize: 16,
                color: Colors.white.withValues(alpha: 0.7),
              ),
            ),
            const SizedBox(height: 24),
            // Percentage Slider
            Container(
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [
                    Theme.of(context)
                        .colorScheme
                        .primary
                        .withValues(alpha: 0.1),
                    Theme.of(context)
                        .colorScheme
                        .primary
                        .withValues(alpha: 0.05),
                  ],
                ),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                    color: Theme.of(context)
                        .colorScheme
                        .primary
                        .withValues(alpha: 0.3)),
              ),
              child: Column(
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'Save',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 18,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 20, vertical: 8),
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            colors: [
                              Theme.of(context).colorScheme.primary,
                              Theme.of(context)
                                  .colorScheme
                                  .primary
                                  .withValues(alpha: 0.7),
                            ],
                          ),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Text(
                          '${_savingsPercentage.toInt()}%',
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.onPrimary,
                            fontSize: 24,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  SliderTheme(
                    data: SliderThemeData(
                      trackHeight: 8,
                      thumbShape:
                          const RoundSliderThumbShape(enabledThumbRadius: 16),
                      overlayShape:
                          const RoundSliderOverlayShape(overlayRadius: 28),
                      activeTrackColor: Theme.of(context).colorScheme.primary,
                      inactiveTrackColor: Colors.white.withValues(alpha: 0.2),
                      thumbColor: Colors.white,
                      overlayColor: Theme.of(context)
                          .colorScheme
                          .primary
                          .withValues(alpha: 0.3),
                    ),
                    child: Slider(
                      value: _savingsPercentage,
                      min: 0,
                      max: 50,
                      divisions: 50,
                      onChanged: (value) {
                        if (value.toInt() != _savingsPercentage.toInt()) {
                          HapticFeedback.selectionClick();
                        }
                        setState(() {
                          _savingsPercentage = value;
                        });
                      },
                    ),
                  ),
                  const SizedBox(height: 8),
                  // Savings persona — reacts live to the slider.
                  AnimatedSwitcher(
                    duration: const Duration(milliseconds: 250),
                    transitionBuilder: (child, animation) => ScaleTransition(
                      scale: animation,
                      child: FadeTransition(opacity: animation, child: child),
                    ),
                    child: Row(
                      key: ValueKey(persona.emoji + persona.label),
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(persona.emoji,
                            style: const TextStyle(fontSize: 28)),
                        const SizedBox(width: 10),
                        Text(
                          persona.label,
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.85),
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 32),
            // Summary Cards
            if (income > 0) ...[
              _buildSummaryCard(
                'Monthly Budget',
                budgetAmount,
                Icons.shopping_bag,
                const Color(0xFF4ECDC4),
              ),
              const SizedBox(height: 16),
              _buildSummaryCard(
                'Monthly Savings',
                savingsAmount,
                Icons.savings,
                const Color(0xFF95E1D3),
              ),
            ],
            const SizedBox(height: 40),
          ],
        ),
      ),
    );
  }

  Widget _buildReadyPage() {
    final income = _income;
    final savingsAmount = income * (_savingsPercentage / 100);
    final budgetAmount = income - savingsAmount;
    final incomeDate = _incomeDate;
    final incomeAccount = _incomeAccount(context.watch<AccountProvider>());

    String money(double v) => UtilityFunction.formatMoney(
          v,
          symbol: _currency.symbol,
          currencyCode: _currency.code,
        );

    return FadeTransition(
      opacity: _fadeAnimation,
      child: Stack(
        children: [
          // Confetti burst behind the content
          Positioned.fill(
            child: IgnorePointer(
              child: AnimatedBuilder(
                animation: _celebrateController,
                builder: (context, _) => CustomPaint(
                  painter: _ConfettiPainter(
                    progress: _celebrateController.value,
                    colors: [
                      Theme.of(context).colorScheme.primary,
                      const Color(0xFF4ECDC4),
                      const Color(0xFFFFD700),
                      const Color(0xFFFF6B6B),
                      const Color(0xFF95E1D3),
                    ],
                  ),
                ),
              ),
            ),
          ),
          SingleChildScrollView(
            padding: const EdgeInsets.all(32),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SizedBox(height: 24),
                // Animated check
                ScaleTransition(
                  scale: CurvedAnimation(
                    parent: _celebrateController,
                    curve: const Interval(0.0, 0.6, curve: Curves.elasticOut),
                  ),
                  child: Center(
                    child: Container(
                      padding: const EdgeInsets.all(24),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: LinearGradient(
                          colors: [
                            Theme.of(context).colorScheme.primary,
                            Theme.of(context)
                                .colorScheme
                                .primary
                                .withValues(alpha: 0.7),
                          ],
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: Theme.of(context)
                                .colorScheme
                                .primary
                                .withValues(alpha: 0.4),
                            blurRadius: 30,
                            spreadRadius: 8,
                          ),
                        ],
                      ),
                      child: const Icon(Icons.check_rounded,
                          size: 64, color: Colors.white),
                    ),
                  ),
                ),
                const SizedBox(height: 28),
                const Text(
                  'You\'re all set! 🎉',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 32,
                    fontWeight: FontWeight.bold,
                    color: Colors.white,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'Here\'s the plan we built together',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 16,
                    color: Colors.white.withValues(alpha: 0.7),
                  ),
                ),
                const SizedBox(height: 32),
                AnimationLimiter(
                  child: Column(
                    children: AnimationConfiguration.toStaggeredList(
                      duration: const Duration(milliseconds: 400),
                      childAnimationBuilder: (widget) => SlideAnimation(
                        verticalOffset: 30,
                        child: FadeInAnimation(child: widget),
                      ),
                      children: [
                        _buildPlanRow(
                          '💱',
                          'Currency',
                          '${_currency.code} (${_currency.symbol})',
                        ),
                        if (_hasIncome) ...[
                          const SizedBox(height: 12),
                          _buildPlanRow('💰', 'Monthly income', money(income)),
                          if (incomeDate != null) ...[
                            const SizedBox(height: 12),
                            _buildPlanRow(
                              '🏦',
                              'Added to ${incomeAccount?.name ?? 'your account'}',
                              _recurIncome
                                  ? 'Monthly from ${DateFormat.MMMd().format(incomeDate)}'
                                  : 'Today',
                            ),
                          ],
                          const SizedBox(height: 12),
                          _buildPlanRow(
                            '🎯',
                            'Savings goal',
                            '${_savingsPercentage.toInt()}%  ·  ${money(savingsAmount)}',
                          ),
                          const SizedBox(height: 12),
                          _buildPlanRow(
                            '🛍️',
                            'Spending budget',
                            money(budgetAmount),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 24),
                Text(
                  _hasIncome
                      ? 'You can change any of this later in Settings'
                      : 'Add income with the + button, or set a budget in the Budget tab, whenever you like',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 13,
                    color: Colors.white.withValues(alpha: 0.45),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPlanRow(String emoji, String label, String value) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white.withValues(alpha: 0.1)),
      ),
      child: Row(
        children: [
          Text(emoji, style: const TextStyle(fontSize: 24)),
          const SizedBox(width: 14),
          Expanded(
            // The value drops below a long label instead of overflowing.
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 12,
              children: [
                Text(
                  label,
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.7),
                    fontSize: 15,
                  ),
                ),
                Text(
                  value,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSummaryCard(
      String label, double amount, IconData icon, Color color) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.05),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white.withValues(alpha: 0.1)),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.2),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, color: color, size: 28),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.7),
                    fontSize: 14,
                  ),
                ),
                const SizedBox(height: 4),
                // Animate value changes as the slider moves.
                TweenAnimationBuilder<double>(
                  tween: Tween(begin: amount, end: amount),
                  duration: const Duration(milliseconds: 200),
                  builder: (context, value, _) => Text(
                    UtilityFunction.formatMoney(
                      value,
                      symbol: _currency.symbol,
                      currencyCode: _currency.code,
                      showDecimals: true,
                    ),
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 24,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Lightweight confetti burst: deterministic particles fanning out from the
/// top-center, fading as [progress] goes 0 → 1. No external packages.
class _ConfettiPainter extends CustomPainter {
  final double progress;
  final List<Color> colors;

  _ConfettiPainter({required this.progress, required this.colors});

  @override
  void paint(Canvas canvas, Size size) {
    if (progress == 0) return;
    final random = math.Random(7); // fixed seed → stable particle layout
    final origin = Offset(size.width / 2, size.height * 0.18);
    final paint = Paint();

    for (int i = 0; i < 60; i++) {
      final angle = random.nextDouble() * 2 * math.pi;
      final velocity = 60 + random.nextDouble() * 220;
      final rotation = random.nextDouble() * 2 * math.pi;
      final color = colors[i % colors.length];
      final isRect = i.isEven;

      // Ease-out travel with slight gravity pull.
      final t = Curves.easeOut.transform(progress);
      final dx = math.cos(angle) * velocity * t;
      final dy = math.sin(angle) * velocity * t + 120 * progress * progress;

      paint.color = color.withValues(alpha: (1 - progress).clamp(0.0, 1.0));

      canvas.save();
      canvas.translate(origin.dx + dx, origin.dy + dy);
      canvas.rotate(rotation + progress * 4 * (i.isEven ? 1 : -1));
      if (isRect) {
        canvas.drawRect(
            Rect.fromCenter(center: Offset.zero, width: 8, height: 4), paint);
      } else {
        canvas.drawCircle(Offset.zero, 3, paint);
      }
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_ConfettiPainter oldDelegate) =>
      oldDelegate.progress != progress;
}
