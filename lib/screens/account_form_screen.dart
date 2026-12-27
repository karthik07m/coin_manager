import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../providers/account_provider.dart';
import '../providers/settings_provider.dart';
import '../providers/transaction_provider.dart';
import '../models/account.dart';
import '../utilities/constants.dart';
import '../utilities/theme_helper.dart';
import '../widgets/discard_changes_dialog.dart';

/// Sentinels for the "what happens to the transactions?" dialog, which
/// otherwise returns the id of the account to move them to.
const int _kDeleteCancelled = -1;
const int _kDeleteTransactions = -2;

class AccountFormScreen extends StatefulWidget {
  static const routeName = '/account-form';

  const AccountFormScreen({super.key});

  @override
  State<AccountFormScreen> createState() => _AccountFormScreenState();
}

class _AccountFormScreenState extends State<AccountFormScreen> {
  final _formKey = GlobalKey<FormState>();
  late TextEditingController _nameController;
  late TextEditingController _balanceController;
  late TextEditingController _creditLimitController;

  String _selectedIcon = 'wallet';
  String _selectedColor = '#4CAF50';
  AccountType _selectedType = AccountType.checking;
  String _selectedCurrency = 'USD';
  bool _isDefault = false;
  Account? _existingAccount;
  bool _isLoading = true;

  /// The form as it was opened, to tell whether anything was changed.
  String? _openedForm;

  String get _form => [
        _nameController.text,
        _balanceController.text,
        _creditLimitController.text,
        _selectedIcon,
        _selectedColor,
        _selectedType.key,
        _selectedCurrency,
        _isDefault,
      ].join('\n');

  String get _saveLabel =>
      _existingAccount != null ? 'Update Account' : 'Save Account';

  final List<Map<String, dynamic>> _iconOptions = [
    {'name': 'Wallet', 'icon': 'wallet', 'data': Icons.account_balance_wallet},
    {'name': 'Bank', 'icon': 'account_balance', 'data': Icons.account_balance},
    {'name': 'Credit Card', 'icon': 'credit_card', 'data': Icons.credit_card},
    {'name': 'Debit Card', 'icon': 'payment', 'data': Icons.payment},
    {'name': 'Savings', 'icon': 'savings', 'data': Icons.savings},
  ];

  final List<String> _colorOptions = [
    '#4CAF50', // Green
    '#2196F3', // Blue
    '#FF9800', // Orange
    '#9C27B0', // Purple
    '#F44336', // Red
    '#00BCD4', // Cyan
    '#FFEB3B', // Yellow
    '#795548', // Brown
  ];

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController();
    _balanceController = TextEditingController();
    _creditLimitController = TextEditingController();

    WidgetsBinding.instance.addPostFrameCallback((_) {
      _loadAccountDetails();
    });
  }

  void _loadAccountDetails() {
    // Default a brand-new account to the base currency.
    _selectedCurrency =
        Provider.of<SettingsProvider>(context, listen: false).currencyCode;
    final accountId = ModalRoute.of(context)?.settings.arguments as int?;
    if (accountId != null) {
      final accountProvider =
          Provider.of<AccountProvider>(context, listen: false);
      _existingAccount = accountProvider.getAccountById(accountId);

      if (_existingAccount != null) {
        setState(() {
          _nameController.text = _existingAccount!.name;
          _selectedIcon = _existingAccount!.icon;
          _selectedColor = _existingAccount!.color;
          _selectedType = _existingAccount!.type;
          _selectedCurrency = _existingAccount!.currency.isEmpty
              ? _selectedCurrency
              : _existingAccount!.currency;
          _isDefault = _existingAccount!.isDefault;
          // Editing shows the CURRENT balance (initial + activity) as the
          // adjustable figure; on save we back it out to a new opening balance.
          final bal = _existingAccount!.currentBalance;
          _balanceController.text = bal == 0 ? '' : bal.toStringAsFixed(2);
          final limit = _existingAccount!.creditLimit;
          _creditLimitController.text =
              (limit == null || limit == 0) ? '' : limit.toStringAsFixed(2);
        });
      }
    }
    setState(() {
      _isLoading = false;
      _openedForm = _form;
    });
  }

  @override
  void dispose() {
    _nameController.dispose();
    _balanceController.dispose();
    _creditLimitController.dispose();
    super.dispose();
  }

  /// "1.2.3" used to be saved as zero. An empty balance only means zero when
  /// there was none to begin with.
  String? _checkAmount(String? value, {bool required = false}) {
    final text = (value ?? '').trim();
    if (text.isEmpty) return required ? 'Enter the balance, or 0' : null;
    return double.tryParse(text) == null ? 'Enter a valid amount' : null;
  }

  Future<void> _saveAccount() async {
    final invalid = _formKey.currentState!.validateGranularly();
    if (invalid.isNotEmpty) {
      // The save button is far below the fields; bring the problem into view.
      await Scrollable.ensureVisible(invalid.first.context,
          alignment: 0.2, duration: const Duration(milliseconds: 250));
      return;
    }

    final accountProvider =
        Provider.of<AccountProvider>(context, listen: false);

    final enteredBalance =
        double.tryParse(_balanceController.text.trim()) ?? 0.0;

    // Credit limit only applies to credit cards; ignore/clear it otherwise.
    final double? enteredLimit = _selectedType.isLiability
        ? double.tryParse(_creditLimitController.text.trim())
        : null;

    bool success;
    if (_existingAccount != null) {
      // The user edited the CURRENT balance. Recover the underlying
      // transaction delta (income - expense) using the OLD type's sign, then
      // set an opening balance so the new type yields the entered current
      // balance — correct even when switching asset <-> liability.
      final previousBalance = _existingAccount!.currentBalance;
      final oldSign = _existingAccount!.isLiability ? -1.0 : 1.0;
      final txnDelta = (_existingAccount!.currentBalance -
              _existingAccount!.initialBalance) *
          oldSign;

      _existingAccount!.update(
        name: _nameController.text.trim(),
        icon: _selectedIcon,
        color: _selectedColor,
        type: _selectedType,
        creditLimit: enteredLimit,
        currency: _selectedCurrency,
      );

      final newSign = _existingAccount!.isLiability ? -1.0 : 1.0;
      _existingAccount!.initialBalance = enteredBalance - newSign * txnDelta;
      success = await accountProvider.updateAccount(_existingAccount!,
          previousBalance: previousBalance);
    } else {
      // Create new account — entered figure is the opening balance.
      final newAccount = Account.createNew(
        name: _nameController.text.trim(),
        icon: _selectedIcon,
        color: _selectedColor,
        type: _selectedType,
        initialBalance: enteredBalance,
        creditLimit: enteredLimit,
        currency: _selectedCurrency,
        isDefault: _isDefault,
      );
      success = await accountProvider.addAccount(newAccount);
    }

    // If user toggled default, update it
    if (success && _isDefault && _existingAccount != null) {
      await accountProvider.setDefaultAccount(_existingAccount!.id!);
    } else if (success && _isDefault && _existingAccount == null) {
      // For new account, reload and set as default
      await accountProvider.loadAccounts();
      final newAccount = accountProvider.accounts
          .firstWhere((acc) => acc.name == _nameController.text.trim());
      await accountProvider.setDefaultAccount(newAccount.id!);
    }

    if (!mounted) return;

    if (success) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            _existingAccount != null
                ? 'Account updated successfully'
                : 'Account created successfully',
          ),
          backgroundColor: AppColors.positive,
        ),
      );
      Navigator.pop(context);
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Failed to save account'),
          backgroundColor: AppColors.negative,
        ),
      );
    }
  }

  Future<void> _deleteAccount() async {
    if (_existingAccount == null) return;

    final accountProvider =
        Provider.of<AccountProvider>(context, listen: false);
    if (_existingAccount!.isDefault) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('This is your default account. '
            'Make another account the default, then delete it.'),
      ));
      return;
    }
    final accountId = _existingAccount!.id!;
    final count = await accountProvider.transactionCountFor(accountId);
    if (!mounted) return;

    // An account with history can't just vanish — its transactions have to go
    // somewhere, or they'd keep counting toward spending with no account
    // behind them. Ask where they should land.
    final int? moveTo = count > 0
        ? await _askWhatHappensToTransactions(accountId, count)
        : null;
    if (!mounted) return;

    if (count > 0 && moveTo == _kDeleteCancelled) return;

    final name = _existingAccount!.name;
    final transactions = '$count ${count == 1 ? 'transaction' : 'transactions'}';
    final confirmed = await _confirmDelete(count == 0
        ? '$name has no transactions. Deleting it can\'t be undone.'
        : moveTo == _kDeleteTransactions
            ? 'Delete $name and its $transactions? This can\'t be undone.'
            : 'Move $transactions to '
                '${accountProvider.getAccountById(moveTo!)?.name} and delete '
                '$name? This can\'t be undone.');
    if (confirmed != true || !mounted) return;

    final success = await accountProvider.deleteAccount(
      accountId,
      reassignToAccountId: moveTo == _kDeleteTransactions ? null : moveTo,
    );

    if (!mounted) return;

    if (success) {
      // The in-memory transaction list still holds the rows we just moved or
      // removed; pull a fresh copy so totals and lists agree with the DB.
      await Provider.of<TransactionProvider>(context, listen: false)
          .reload();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            moveTo == null || moveTo == _kDeleteTransactions
                ? 'Account deleted'
                : 'Account deleted — transactions moved',
          ),
          backgroundColor: AppColors.positive,
        ),
      );
      Navigator.pop(context);
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Could not delete this account'),
          backgroundColor: AppColors.negative,
        ),
      );
    }
  }

  Future<bool?> _confirmDelete(String message) {
    return showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: context.appSurface,
        title: Row(
          children: [
            Icon(Icons.warning, color: AppColors.negative, size: 24),
            const SizedBox(width: 8),
            Expanded(child: Text('Delete account', style: AppTextStyles.h3)),
          ],
        ),
        content: Text(
          message,
          style: AppTextStyles.bodyMedium,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text('Cancel',
                style: AppTextStyles.bodyMedium
                    .copyWith(color: context.textSecondary)),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text('Delete',
                style: AppTextStyles.bodyMedium
                    .copyWith(color: AppColors.negative)),
          ),
        ],
      ),
    );
  }

  /// Returns the id of the account to move transactions to,
  /// [_kDeleteTransactions] to delete them too, or [_kDeleteCancelled].
  Future<int> _askWhatHappensToTransactions(int accountId, int count) async {
    final others = Provider.of<AccountProvider>(context, listen: false)
        .accounts
        .where((a) => a.id != accountId)
        .toList();

    final result = await showDialog<int>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        // A long list of accounts has to stay reachable.
        scrollable: true,
        backgroundColor: context.appSurface,
        title: Row(
          children: [
            const Icon(Icons.warning_amber_rounded,
                color: AppColors.warning, size: 24),
            const SizedBox(width: 8),
            Expanded(child: Text('Delete account', style: AppTextStyles.h3)),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${_existingAccount!.name} has $count '
              '${count == 1 ? 'transaction' : 'transactions'}. '
              'Choose what happens to ${count == 1 ? 'it' : 'them'}.',
              style: AppTextStyles.bodyMedium,
            ),
            const SizedBox(height: 16),
            if (others.isNotEmpty) ...[
              Text('Move to',
                  style: AppTextStyles.caption.copyWith(
                    color: context.textSecondary,
                    fontWeight: FontWeight.w700,
                  )),
              const SizedBox(height: 6),
              ...others.map(
                (a) => ListTile(
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  leading: Icon(Icons.swap_horiz_rounded,
                      size: 20, color: context.appAccent),
                  title: Text(a.name, style: AppTextStyles.bodyMedium),
                  onTap: () => Navigator.pop(dialogContext, a.id),
                ),
              ),
              const Divider(height: 20),
            ],
            InkWell(
              onTap: () => Navigator.pop(dialogContext, _kDeleteTransactions),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Row(
                  children: [
                    Icon(Icons.delete_outline_rounded,
                        size: 20, color: AppColors.negative),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        'Delete ${count == 1 ? 'it' : 'them'} too',
                        style: AppTextStyles.bodyMedium
                            .copyWith(color: AppColors.negative),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, _kDeleteCancelled),
            child: Text('Cancel',
                style: AppTextStyles.bodyMedium
                    .copyWith(color: context.textSecondary)),
          ),
        ],
      ),
    );
    return result ?? _kDeleteCancelled;
  }

  IconData _iconForType(AccountType type) {
    switch (type) {
      case AccountType.checking:
        return Icons.account_balance;
      case AccountType.savings:
        return Icons.savings;
      case AccountType.cash:
        return Icons.account_balance_wallet;
      case AccountType.creditCard:
        return Icons.credit_card;
      case AccountType.investment:
        return Icons.trending_up;
      case AccountType.other:
        return Icons.account_balance_wallet_outlined;
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return Scaffold(
        backgroundColor: context.appBackground,
        appBar: AppBar(backgroundColor: context.appBackground),
        body: const Center(child: CircularProgressIndicator()),
      );
    }

    // The save button sits below the fold, so it's easy to go back thinking
    // the new balance was kept.
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final leave = _form == _openedForm ||
            await confirmDiscardChanges(context,
                'This account is not saved yet. To keep your changes, tap "$_saveLabel" at the bottom.');
        if (leave && context.mounted) Navigator.pop(context);
      },
      child: Scaffold(
        backgroundColor: context.appBackground,
        appBar: AppBar(
          backgroundColor: context.appBackground,
          title: Text(
            _existingAccount != null ? 'Edit Account' : 'Add Account',
          ),
          elevation: 0,
          actions: [
            if (_existingAccount != null)
              IconButton(
                tooltip: 'Delete account',
                onPressed: _deleteAccount,
                icon: Icon(Icons.delete, color: AppColors.negative),
              ),
          ],
        ),
        body: GestureDetector(
          onTap: () => FocusScope.of(context).unfocus(),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(AppDimensions.spacing16),
            child: Form(
              key: _formKey,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Name Field
                  TextFormField(
                    controller: _nameController,
                    decoration: InputDecoration(
                      labelText: 'Account Name',
                      hintText: 'e.g., My Savings, Business Account',
                      prefixIcon: const Icon(Icons.title),
                      filled: true,
                      fillColor: context.appSurface,
                      border: OutlineInputBorder(
                        borderRadius:
                            BorderRadius.circular(AppDimensions.radiusMedium),
                        borderSide: BorderSide.none,
                      ),
                    ),
                    validator: (value) {
                      if (value == null || value.isEmpty) {
                        return 'Please enter an account name';
                      }
                      return null;
                    },
                  ),

                  const SizedBox(height: AppDimensions.spacing24),

                  // Account Type
                  Text(
                    'Account Type',
                    style: AppTextStyles.bodyMedium.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: AppDimensions.spacing12),
                  Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: AccountType.values.map((type) {
                      final isSelected = _selectedType == type;
                      return GestureDetector(
                        onTap: () => setState(() => _selectedType = type),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 10,
                          ),
                          decoration: BoxDecoration(
                            color: isSelected
                                ? context.appAccent
                                : context.appSurface,
                            borderRadius: BorderRadius.circular(24),
                            border: Border.all(
                              color: isSelected
                                  ? context.appAccent
                                  : context.textSecondary
                                      .withValues(alpha: 0.2),
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                _iconForType(type),
                                size: 16,
                                color: isSelected
                                    ? Colors.white
                                    : context.textSecondary,
                              ),
                              const SizedBox(width: 6),
                              Text(
                                type.label,
                                style: AppTextStyles.bodySmall.copyWith(
                                  color: isSelected
                                      ? Colors.white
                                      : context.textSecondary,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    }).toList(),
                  ),

                  const SizedBox(height: AppDimensions.spacing24),

                  // Currency
                  Text(
                    'Currency',
                    style: AppTextStyles.bodyMedium
                        .copyWith(fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: AppDimensions.spacing12),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    decoration: BoxDecoration(
                      color: context.appSurface,
                      borderRadius:
                          BorderRadius.circular(AppDimensions.radiusMedium),
                    ),
                    child: DropdownButtonHideUnderline(
                      child: DropdownButton<String>(
                        isExpanded: true,
                        value: _selectedCurrency,
                        dropdownColor: context.appSurface,
                        borderRadius:
                            BorderRadius.circular(AppDimensions.radiusMedium),
                        items: appCurrencies
                            .map(
                              (c) => DropdownMenuItem<String>(
                                value: c.code,
                                child: Text(
                                  '${c.flag}  ${c.code} · ${c.name}  (${c.symbol})',
                                  style: AppTextStyles.bodyMedium,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            )
                            .toList(),
                        onChanged: (v) => setState(
                            () => _selectedCurrency = v ?? _selectedCurrency),
                      ),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'This account\'s balance is held in this currency; net worth '
                    'converts it to your base currency using live rates.',
                    style: AppTextStyles.caption
                        .copyWith(color: context.textSecondary),
                  ),

                  const SizedBox(height: AppDimensions.spacing24),

                  // Balance field
                  Text(
                    _existingAccount != null
                        ? 'Current Balance'
                        : 'Opening Balance',
                    style: AppTextStyles.bodyMedium.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: AppDimensions.spacing8),
                  TextFormField(
                    controller: _balanceController,
                    validator: (value) => _checkAmount(value,
                        required: (_existingAccount?.currentBalance ?? 0) != 0),
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                      signed: true,
                    ),
                    inputFormatters: [
                      FilteringTextInputFormatter.allow(RegExp(r'[0-9.\-]')),
                    ],
                    decoration: InputDecoration(
                      hintText: '0.00',
                      prefixText:
                          '${currencySymbolForCode(_selectedCurrency)} ',
                      filled: true,
                      fillColor: context.appSurface,
                      border: OutlineInputBorder(
                        borderRadius:
                            BorderRadius.circular(AppDimensions.radiusMedium),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    _selectedType.isLiability
                        ? 'For a credit card, enter what you currently owe (0 for a fresh card).'
                        : 'The money currently in this account.',
                    style: AppTextStyles.caption.copyWith(
                      color: context.textSecondary,
                    ),
                  ),

                  // Credit Limit — credit cards only
                  if (_selectedType.isLiability) ...[
                    const SizedBox(height: AppDimensions.spacing24),
                    Text(
                      'Credit Limit',
                      style: AppTextStyles.bodyMedium.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: AppDimensions.spacing8),
                    TextFormField(
                      controller: _creditLimitController,
                      validator: _checkAmount,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      inputFormatters: [
                        FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
                      ],
                      decoration: InputDecoration(
                        hintText: '0.00',
                        prefixText:
                            '${currencySymbolForCode(_selectedCurrency)} ',
                        filled: true,
                        fillColor: context.appSurface,
                        border: OutlineInputBorder(
                          borderRadius:
                              BorderRadius.circular(AppDimensions.radiusMedium),
                          borderSide: BorderSide.none,
                        ),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'The card\'s total limit. We show your available credit as '
                      'limit minus what you owe. Leave blank to skip.',
                      style: AppTextStyles.caption.copyWith(
                        color: context.textSecondary,
                      ),
                    ),
                  ],

                  const SizedBox(height: AppDimensions.spacing24),

                  // Icon Selector
                  Text(
                    'Icon',
                    style: AppTextStyles.bodyMedium.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: AppDimensions.spacing12),
                  Wrap(
                    spacing: 12,
                    runSpacing: 12,
                    children: _iconOptions.map((option) {
                      final isSelected = _selectedIcon == option['icon'];
                      return GestureDetector(
                        onTap: () {
                          setState(() {
                            _selectedIcon = option['icon'] as String;
                          });
                        },
                        child: Container(
                          padding: const EdgeInsets.all(16),
                          decoration: BoxDecoration(
                            color: isSelected
                                ? context.appAccent.withValues(alpha: 0.1)
                                : context.appSurface,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: isSelected
                                  ? context.appAccent
                                  : context.textSecondary
                                      .withValues(alpha: 0.2),
                              width: isSelected ? 2 : 1,
                            ),
                          ),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                option['data'] as IconData,
                                color: isSelected
                                    ? context.appAccent
                                    : context.textSecondary,
                                size: 28,
                              ),
                              const SizedBox(height: 4),
                              Text(
                                option['name'] as String,
                                style: AppTextStyles.caption.copyWith(
                                  color: isSelected
                                      ? context.appAccentText
                                      : context.textSecondary,
                                  fontWeight: isSelected
                                      ? FontWeight.bold
                                      : FontWeight.normal,
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    }).toList(),
                  ),

                  const SizedBox(height: AppDimensions.spacing24),

                  // Color Selector
                  Text(
                    'Color',
                    style: AppTextStyles.bodyMedium.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: AppDimensions.spacing12),
                  Wrap(
                    spacing: 12,
                    runSpacing: 12,
                    children: _colorOptions.map((colorHex) {
                      final color = Color(Account.colorFromHex(colorHex));
                      final isSelected = _selectedColor == colorHex;
                      return GestureDetector(
                        onTap: () {
                          setState(() {
                            _selectedColor = colorHex;
                          });
                        },
                        child: Container(
                          width: 56,
                          height: 56,
                          decoration: BoxDecoration(
                            color: color,
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: isSelected
                                  ? Colors.white
                                  : Colors.transparent,
                              width: 3,
                            ),
                            boxShadow: isSelected
                                ? [
                                    BoxShadow(
                                      color: color.withValues(alpha: 0.5),
                                      blurRadius: 8,
                                      spreadRadius: 2,
                                    ),
                                  ]
                                : null,
                          ),
                          child: isSelected
                              ? const Icon(Icons.check,
                                  color: Colors.white, size: 28)
                              : null,
                        ),
                      );
                    }).toList(),
                  ),

                  const SizedBox(height: AppDimensions.spacing24),

                  // Set as Default Toggle
                  Container(
                    padding: const EdgeInsets.all(AppDimensions.spacing16),
                    decoration: BoxDecoration(
                      color: context.appSurface,
                      borderRadius:
                          BorderRadius.circular(AppDimensions.radiusMedium),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.star,
                          color: _isDefault
                              ? context.appAccent
                              : context.textSecondary,
                        ),
                        const SizedBox(width: AppDimensions.spacing12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Set as Default Account',
                                style: AppTextStyles.bodyMedium.copyWith(
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              Text(
                                _existingAccount?.isDefault ?? false
                                    ? 'To change this, make another account the default'
                                    : 'Use this account for new transactions',
                                style: AppTextStyles.caption.copyWith(
                                  color: context.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Switch(
                          value: _isDefault,
                          // One account must be the default, so it is
                          // changed by choosing another, not by switching off.
                          onChanged: _existingAccount?.isDefault ?? false
                              ? null
                              : (value) => setState(() => _isDefault = value),
                          activeColor: context.appAccent,
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: AppDimensions.spacing32),

                  // Save Button
                  SizedBox(
                    width: double.infinity,
                    height: AppDimensions.buttonHeight,
                    child: ElevatedButton(
                      onPressed: _saveAccount,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: context.appAccent,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(
                          borderRadius:
                              BorderRadius.circular(AppDimensions.radiusMedium),
                        ),
                      ),
                      child: Text(
                        _saveLabel,
                        style: AppTextStyles.button,
                      ),
                    ),
                  ),

                  const SizedBox(height: 100),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
