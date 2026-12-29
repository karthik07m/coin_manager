import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../models/account.dart';
import '../models/transaction.dart';
import '../providers/account_provider.dart';
import '../providers/ai_assistant_provider.dart';
import '../providers/category_provider.dart';
import '../providers/monthly_budget_provider.dart';
import '../providers/settings_provider.dart';
import '../providers/transaction_provider.dart';
import '../utilities/budget_period.dart';
import '../utilities/budget_rules.dart';
import '../utilities/constants.dart';
import '../utilities/functions.dart';
import '../utilities/id_generator.dart';
import '../utilities/theme_helper.dart';
import '../widgets/animated_number.dart';
import '../widgets/calculator_field.dart';
import 'balance_card.dart' show balanceCardColor;
import 'cloud_sync_screen.dart';

/// First run: what Coinly does, what you earn, what you want to save.
/// It wears the app's own theme, so setup already looks like the app.
class OnboardingScreen extends StatefulWidget {
  static const routeName = '/onboarding';

  const OnboardingScreen({super.key});

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  static const _welcome = 0, _incomeStep = 1, _budgetStep = 2;

  final PageController _pageController = PageController();
  final TextEditingController _incomeController = TextEditingController();

  int _page = _welcome;
  bool _recurIncome = false;
  int _selectedIncomeDay = 1; // Day of month for recurring income
  double _savingsPercentage = 20;
  bool _isCompleting = false;

  bool _addThisMonth = true;
  int? _incomeAccountId; // null until the user picks one

  /// Starts as the currency of the phone's region.
  AppCurrency _currency = currencyForCountry(
      WidgetsBinding.instance.platformDispatcher.locale.countryCode);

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
        DateTime(
            now.year, now.month + (_addThisMonth ? 0 : 1), _selectedIncomeDay),
        now);
  }

  @override
  void initState() {
    super.initState();
    Provider.of<AccountProvider>(context, listen: false).loadAccounts();
    // Live-update the button and the money math as income is typed.
    _incomeController.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _pageController.dispose();
    _incomeController.dispose();
    super.dispose();
  }

  void _goTo(int page) {
    HapticFeedback.selectionClick();
    setState(() => _page = page);
    if (page == _budgetStep) {
      context.read<CategoryProvider>().fetchAllCategories();
    }
    if (MediaQuery.disableAnimationsOf(context)) {
      _pageController.jumpToPage(page);
    } else {
      _pageController.animateToPage(page,
          duration: const Duration(milliseconds: 350),
          curve: Curves.easeOutCubic);
    }
  }

  /// Savings are a share of income, so without income setup ends there.
  void _next() => _page == _budgetStep || (_page == _incomeStep && !_hasIncome)
      ? _completeOnboarding()
      : _goTo(_page + 1);

  String _money(double value) => UtilityFunction.formatMoney(value,
      symbol: _currency.symbol, currencyCode: _currency.code);

  /// Rounded to cents against the budget, so the categories add up to exactly
  /// the budget instead of a few paise over it.
  Map<String, double> _allocation(CategoryProvider provider, double budget) =>
      roundAllocationToTotal(
        calculateBudgetAllocation(
          totalBudget: budget,
          rule: _selectedBudgetRule,
          categoryNames: [
            for (final c in provider.categories)
              if (c.isExpense) c.name,
          ],
        ),
        budget,
      );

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
    final categoryProvider =
        Provider.of<CategoryProvider>(context, listen: false);
    final incomeDate = _incomeDate;

    // Save currency to settings
    await settingsProvider.setCurrency(_currency.code, _currency.symbol);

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
      await categoryProvider.fetchAllCategories();
      for (final entry in _allocation(categoryProvider, budget).entries) {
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
    Navigator.of(context).pushReplacementNamed('/');
  }

  Future<void> _askForNotifications() async {
    if (kIsWeb) return; // browsers get no reminders from this app
    final settings = context.read<SettingsProvider>();
    final remind = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: const Text('Want a daily reminder?'),
        content: Text(
            'One notification at ${settings.notificationTime.format(ctx)} to '
            'add what you spent. You can change the time or turn it off in '
            'Settings.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('No thanks'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Remind me'),
          ),
        ],
      ),
    );
    try {
      // Saves a "no" too: reminders are on by default, so an unsaved one
      // was scheduled anyway at the next launch.
      await settings.toggleNotifications(remind ?? false);
    } catch (e) {
      debugPrint('Reminder setup failed: $e'); // never blocks finishing setup
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: _page == _welcome && !_isCompleting,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !_isCompleting) _goTo(_page - 1);
      },
      child: Scaffold(
        backgroundColor: context.appBackground,
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: Column(
                children: [
                  SizedBox(
                    height: 56,
                    child: _page == _welcome
                        ? null
                        : Row(
                            children: [
                              const SizedBox(width: 8),
                              IconButton(
                                tooltip: 'Back',
                                icon: const Icon(Icons.arrow_back_rounded),
                                onPressed: _isCompleting
                                    ? null
                                    : () => _goTo(_page - 1),
                              ),
                              const Spacer(),
                              Text(
                                '$_page of 2',
                                style: AppTextStyles.bodyMedium
                                    .copyWith(color: context.textSecondary),
                              ),
                              const SizedBox(width: 24),
                            ],
                          ),
                  ),
                  Expanded(
                    child: PageView(
                      controller: _pageController,
                      physics: const NeverScrollableScrollPhysics(),
                      children: [
                        _buildWelcome(),
                        _buildIncome(),
                        _buildBudget(),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(24, 12, 24, 16),
                    child: _buildActions(),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildActions() {
    const size = Size.fromHeight(52);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        FilledButton(
          style: FilledButton.styleFrom(
            minimumSize: size,
            textStyle: AppTextStyles.button.copyWith(fontFamily: 'Inter'),
          ),
          onPressed: _isCompleting ? null : _next,
          child: Text(_isCompleting
              ? 'Setting up…'
              : switch (_page) {
                  _welcome => 'Get started',
                  _incomeStep => _hasIncome ? 'Continue' : 'Skip for now',
                  _ => 'Finish setup',
                }),
        ),
        if (_page == _welcome) ...[
          const SizedBox(height: 4),
          TextButton(
            style: TextButton.styleFrom(
              minimumSize: size,
              foregroundColor: context.appAccentText,
              textStyle: AppTextStyles.button.copyWith(fontFamily: 'Inter'),
            ),
            onPressed: () =>
                Navigator.pushNamed(context, CloudSyncScreen.routeName),
            child: const Text('I already use Coinly'),
          ),
        ],
      ],
    );
  }

  Widget _buildPage({
    required String title,
    required String intro,
    required List<Widget> children,
    Widget? above,
  }) {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (above != null) above,
          Semantics(
            header: true,
            child: Text(
              title,
              style: AppTextStyles.h1.copyWith(
                fontSize: 30,
                letterSpacing: -0.6,
                color: context.textPrimary,
              ),
            ),
          ),
          const SizedBox(height: 10),
          Text(
            intro,
            style: AppTextStyles.bodyLarge.copyWith(
              color: context.textSecondary,
              fontWeight: FontWeight.w400,
              letterSpacing: 0,
            ),
          ),
          const SizedBox(height: 24),
          ...children,
        ],
      ),
    );
  }

  Widget _buildWelcome() => _buildPage(
        above: Padding(
          padding: const EdgeInsets.only(bottom: 28),
          child: Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: Image.asset(
                  'assets/app_icon/coinly_android_icon_1024.png',
                  width: 36,
                  height: 36,
                  cacheWidth: 144,
                ),
              ),
              const SizedBox(width: 10),
              Text('Coinly',
                  style: AppTextStyles.h3.copyWith(
                      fontWeight: FontWeight.w700, color: context.textPrimary)),
            ],
          ),
        ),
        title: 'Know what\'s left before you spend it',
        intro: 'Add what you earn and spend, and Coinly keeps the total. '
            'Free, with no ads and no bank login.',
        children: [_ExampleMonth(currency: _currency)],
      );

  Widget _buildIncome() {
    final accounts = context.watch<AccountProvider>();
    return _buildPage(
      title: 'What do you earn in a month?',
      intro: 'It\'s optional. Coinly uses it to suggest a budget and show '
          'what you have left.',
      children: [
        _Group(children: [
          ListTile(
            title: const Text('Currency'),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '${_currency.flag}  ${_currency.code} ${_currency.symbol}',
                  style: AppTextStyles.bodyLarge
                      .copyWith(color: context.textPrimary),
                ),
                const SizedBox(width: 4),
                Icon(Icons.expand_more_rounded, color: context.textSecondary),
              ],
            ),
            onTap: _pickCurrency,
          ),
        ]),
        const SizedBox(height: 12),
        CalculatorTextFormField(
          controller: _incomeController,
          currencySymbol: _currency.symbol,
        ),
        if (_hasIncome) ...[
          const SizedBox(height: 24),
          Text('Paid into',
              style: AppTextStyles.sectionTitle
                  .copyWith(color: context.textPrimary)),
          const SizedBox(height: 4),
          Wrap(
            spacing: 8,
            children: [
              for (final a in accounts.accounts.where((a) => !a.isLiability))
                ChoiceChip(
                  label: Text(a.name),
                  selected: a == _incomeAccount(accounts),
                  onSelected: (_) => setState(() => _incomeAccountId = a.id),
                ),
            ],
          ),
          const SizedBox(height: 16),
          _Group(children: [
            SwitchListTile(
              title: const Text('Add this month\'s income'),
              value: _addThisMonth,
              onChanged: (value) => setState(() => _addThisMonth = value),
            ),
            SwitchListTile(
              title: const Text('Add it every month'),
              subtitle: const Text('Stop it any time in Settings > Recurring'),
              value: _recurIncome,
              onChanged: (value) => setState(() => _recurIncome = value),
            ),
            if (_recurIncome)
              ListTile(
                title: const Text('Pay day'),
                trailing: DropdownButton<int>(
                  value: _selectedIncomeDay,
                  underline: const SizedBox(),
                  items: [
                    for (var day = 1; day <= 28; day++)
                      DropdownMenuItem(value: day, child: Text('Day $day')),
                  ],
                  onChanged: (day) => setState(() => _selectedIncomeDay = day!),
                ),
              ),
          ]),
        ],
      ],
    );
  }

  Future<void> _pickCurrency() async {
    final picked = await showModalBottomSheet<AppCurrency>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      backgroundColor: context.appBackground,
      builder: (_) => _CurrencySheet(selected: _currency),
    );
    if (picked != null && mounted) setState(() => _currency = picked);
  }

  Widget _buildBudget() {
    final categories = context.watch<CategoryProvider>();
    final saved = _income * _savingsPercentage / 100;
    final budget = _income - saved;
    final icons = {for (final c in categories.categories) c.name: c.icon};

    return _buildPage(
      title: 'How much do you want to save?',
      intro: 'The rest is your budget for the month.',
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _figure('Save', saved, '${_savingsPercentage.toInt()}% of income'),
            const SizedBox(width: 16),
            _figure('Spend', budget, 'About ${_money(budget / 30)} a day'),
          ],
        ),
        const SizedBox(height: 8),
        SliderTheme(
          // 50 steps would draw 50 dots along the track.
          data: const SliderThemeData(
              tickMarkShape: RoundSliderTickMarkShape(tickMarkRadius: 0)),
          child: Slider(
            padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 8),
            value: _savingsPercentage,
            max: 50,
            divisions: 50,
            semanticFormatterCallback: (v) => 'Save ${v.toInt()}%',
            onChanged: (value) {
              HapticFeedback.selectionClick();
              setState(() => _savingsPercentage = value);
            },
          ),
        ),
        const SizedBox(height: 16),
        Text('Your starting budget',
            style: AppTextStyles.sectionTitle
                .copyWith(color: context.textPrimary)),
        const SizedBox(height: 2),
        Text('Change any amount later in the Budget tab.',
            style: AppTextStyles.bodyMedium
                .copyWith(color: context.textSecondary)),
        const SizedBox(height: 12),
        _Group(children: [
          for (final MapEntry(key: name, value: amount)
              in _allocation(categories, budget).entries)
            _MoneyRow(
              icon: icons[name] ?? '',
              label: name,
              amount: _money(amount),
            ),
        ]),
      ],
    );
  }

  Widget _figure(String label, double amount, String note) => Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label,
                style: AppTextStyles.bodyMedium
                    .copyWith(color: context.textSecondary)),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                _money(amount),
                style: AppTextStyles.amount.copyWith(
                    fontSize: 28,
                    letterSpacing: -0.8,
                    color: context.textPrimary),
              ),
            ),
            Text(note,
                style: AppTextStyles.bodySmall
                    .copyWith(color: context.textSecondary)),
          ],
        ),
      );
}

/// Rows on one card, the way Settings groups them.
class _Group extends StatelessWidget {
  final List<Widget> children;

  const _Group({required this.children});

  @override
  Widget build(BuildContext context) => Material(
        color: context.appSurface,
        borderRadius: BorderRadius.circular(AppDimensions.radiusMedium),
        clipBehavior: Clip.antiAlias,
        child: ListTileTheme.merge(
          contentPadding: const EdgeInsets.symmetric(horizontal: 20),
          titleTextStyle: AppTextStyles.bodyLarge.copyWith(
              fontFamily: 'Inter',
              letterSpacing: 0,
              color: context.textPrimary),
          subtitleTextStyle: AppTextStyles.bodyMedium
              .copyWith(fontFamily: 'Inter', color: context.textSecondary),
          child: Column(children: children),
        ),
      );
}

class _MoneyRow extends StatelessWidget {
  final String icon;
  final String label;
  final String amount;
  final Color? amountColor;

  const _MoneyRow({
    required this.icon,
    required this.label,
    required this.amount,
    this.amountColor,
  });

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
        child: Row(
          children: [
            Image.asset(icon,
                width: 24,
                height: 24,
                errorBuilder: (_, __, ___) => Icon(Icons.category_outlined,
                    size: 24, color: context.textSecondary)),
            const SizedBox(width: 14),
            Expanded(
              child: Text(label,
                  style: AppTextStyles.bodyLarge
                      .copyWith(color: context.textPrimary, letterSpacing: 0)),
            ),
            const SizedBox(width: 8),
            Text(amount,
                style: AppTextStyles.amount.copyWith(
                    fontSize: 16, color: amountColor ?? context.textPrimary)),
          ],
        ),
      );
}

/// Home's "Left this month" card working on a made-up month: each entry
/// lands and the figure follows. Plays once.
class _ExampleMonth extends StatefulWidget {
  final AppCurrency currency;

  const _ExampleMonth({required this.currency});

  @override
  State<_ExampleMonth> createState() => _ExampleMonthState();
}

class _ExampleMonthState extends State<_ExampleMonth>
    with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 2600));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.value = 1;
    } else if (_controller.isDismissed) {
      _controller.forward();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ex = AiAssistantProvider.examplesFor(widget.currency.code);
    final entries = [
      ('salary', 'Salary', double.parse(ex.salary)),
      ('rent', 'Rent', -double.parse(ex.rent)),
      ('food', 'Lunch', -double.parse(ex.lunch)),
      ('tea', 'Coffee', -double.parse(ex.coffee)),
    ];
    String money(double v) => UtilityFunction.formatMoney(v,
        symbol: widget.currency.symbol, currencyCode: widget.currency.code);
    double left(int count) =>
        entries.take(count).fold(0, (sum, entry) => sum + entry.$3);

    return Semantics(
      label: 'Example month: ${money(left(entries.length))} left after salary, '
          'rent, lunch and coffee',
      excludeSemantics: true,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 20),
        decoration: BoxDecoration(
          color: balanceCardColor(context),
          borderRadius: BorderRadius.circular(28),
        ),
        child: AnimatedBuilder(
          animation: _controller,
          builder: (context, _) {
            // The first entry is there from the start, so the card is never
            // empty.
            final shown =
                1 + (_controller.value * (entries.length - 1)).floor();
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text('Left this month',
                            style: AppTextStyles.bodyMedium.copyWith(
                                color: context.textSecondary,
                                fontWeight: FontWeight.w600)),
                      ),
                      Text('Example',
                          style: AppTextStyles.bodySmall
                              .copyWith(color: context.textSecondary)),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: AnimatedNumber(
                      value: left(shown),
                      duration: MediaQuery.disableAnimationsOf(context)
                          ? Duration.zero
                          : const Duration(milliseconds: 600),
                      formatter: money,
                      style: AppTextStyles.h1.copyWith(
                          fontSize: 40,
                          letterSpacing: -1.4,
                          color: context.textPrimary),
                    ),
                  ),
                ),
                for (final (i, (icon, label, amount)) in entries.indexed)
                  AnimatedSlide(
                    offset: Offset(0, i < shown ? 0 : 0.4),
                    duration: AppDurations.medium,
                    curve: Curves.easeOutCubic,
                    child: AnimatedOpacity(
                      opacity: i < shown ? 1 : 0,
                      duration: AppDurations.medium,
                      child: _MoneyRow(
                        icon: 'assets/categories/$icon.png',
                        label: label,
                        amount: '${amount < 0 ? '-' : '+'}'
                            '${money(amount.abs())}',
                        amountColor: amount < 0
                            ? AppColors.negative
                            : AppColors.positive,
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _CurrencySheet extends StatefulWidget {
  final AppCurrency selected;

  const _CurrencySheet({required this.selected});

  @override
  State<_CurrencySheet> createState() => _CurrencySheetState();
}

class _CurrencySheetState extends State<_CurrencySheet> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final matches = [
      widget.selected,
      ...appCurrencies.where((c) => c != widget.selected),
    ]
        .where((c) => '${c.code} ${c.name}'.toLowerCase().contains(_query))
        .toList();

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.7,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: TextField(
                decoration: const InputDecoration(
                  hintText: 'Search currencies',
                  prefixIcon: Icon(Icons.search_rounded),
                ),
                onChanged: (text) =>
                    setState(() => _query = text.trim().toLowerCase()),
              ),
            ),
            Expanded(
              child: matches.isEmpty
                  ? Center(
                      child: Text('No currency matches that.',
                          style: AppTextStyles.bodyMedium
                              .copyWith(color: context.textSecondary)))
                  : ListView.builder(
                      itemCount: matches.length,
                      itemBuilder: (context, i) {
                        final c = matches[i];
                        return ListTile(
                          leading: Text(c.flag,
                              style: const TextStyle(fontSize: 24)),
                          title: Text(c.name),
                          subtitle: Text('${c.code} ${c.symbol}'),
                          selected: c == widget.selected,
                          trailing: c == widget.selected
                              ? const Icon(Icons.check_rounded)
                              : null,
                          onTap: () => Navigator.pop(context, c),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
