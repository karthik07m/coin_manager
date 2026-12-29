import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:speech_to_text/speech_recognition_result.dart';
import 'package:speech_to_text/speech_to_text.dart' as stt;

import '../models/ai_intent.dart';
import '../models/ai_message.dart';
import '../models/transaction.dart';
import '../providers/account_provider.dart';
import '../providers/ai_assistant_provider.dart';
import '../providers/category_provider.dart';
import '../providers/monthly_budget_provider.dart';
import '../providers/settings_provider.dart';
import '../providers/transaction_provider.dart';
import '../utilities/budget_period.dart';
import '../utilities/budget_projection.dart';
import '../utilities/budget_scope_summary.dart';
import '../utilities/constants.dart';
import '../utilities/functions.dart';
import '../utilities/theme_helper.dart';

class AiAssistantScreen extends StatefulWidget {
  static const routeName = '/ai-assistant';

  final bool reserveBottomNavigationSpace;

  /// Jumps to the Charts tab. Summary replies offer it as a chip, since a
  /// month's spending is easier to read as a chart than as a list.
  final VoidCallback? onOpenCharts;

  const AiAssistantScreen({
    super.key,
    this.reserveBottomNavigationSpace = false,
    this.onOpenCharts,
  });

  @override
  State<AiAssistantScreen> createState() => _AiAssistantScreenState();
}

class _AiAssistantScreenState extends State<AiAssistantScreen> {
  final TextEditingController _controller = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  final FocusNode _inputFocusNode = FocusNode();

  // Voice input: on-device speech recognition feeding the same text pipeline.
  final stt.SpeechToText _speech = stt.SpeechToText();
  bool _speechReady = false;
  bool _isListening = false;
  bool _hasText = false;

  /// Scrolled up from the newest message, so a way back down is offered.
  bool _awayFromEnd = false;

  Future<void> _toggleListening() async {
    if (_isListening) {
      await _speech.stop();
      setState(() => _isListening = false);
      return;
    }

    if (!_speechReady) {
      _speechReady = await _speech.initialize(
        onStatus: (status) {
          // The engine stops itself on silence — reflect that in the UI.
          if (status == 'notListening' || status == 'done') {
            if (mounted && _isListening) {
              setState(() => _isListening = false);
            }
          }
        },
        onError: (_) {
          if (mounted) setState(() => _isListening = false);
        },
      );
      if (!_speechReady) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                  'Voice input unavailable — check the microphone permission.'),
            ),
          );
        }
        return;
      }
    }

    HapticFeedback.lightImpact();
    setState(() => _isListening = true);
    await _speech.listen(
      listenOptions: stt.SpeechListenOptions(
        listenMode: stt.ListenMode.dictation,
        partialResults: true,
      ),
      onResult: _onSpeechResult,
    );
  }

  void _onSpeechResult(SpeechRecognitionResult result) {
    // Live transcript in the input field; auto-send on the final result.
    _controller.text = result.recognizedWords;
    _controller.selection =
        TextSelection.collapsed(offset: _controller.text.length);
    if (result.finalResult && result.recognizedWords.trim().isNotEmpty) {
      setState(() => _isListening = false);
      _send();
    }
  }

  @override
  void initState() {
    super.initState();
    _controller.addListener(() {
      final hasText = _controller.text.trim().isNotEmpty;
      if (hasText != _hasText) setState(() => _hasText = hasText);
    });
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final categoryProvider =
          Provider.of<CategoryProvider>(context, listen: false);
      final accountProvider =
          Provider.of<AccountProvider>(context, listen: false);

      if (categoryProvider.categories.isEmpty) {
        await categoryProvider.fetchAllCategories();
      }
      if (!accountProvider.isLoaded) {
        await accountProvider.loadAccounts();
      }
    });
  }

  /// One per message, so a long reply can be scrolled to its beginning.
  final _rowKeys = Expando<GlobalKey>();

  /// Runs on scrolling and when the chat grows or is cleared.
  bool _onChatMoved(Notification n) {
    final metrics = switch (n) {
      ScrollNotification(depth: 0) => n.metrics,
      ScrollMetricsNotification(depth: 0) => n.metrics,
      _ => null,
    };
    if (metrics == null) return false;
    final away = metrics.extentAfter > 240;
    if (away != _awayFromEnd) setState(() => _awayFromEnd = away);
    return false;
  }

  @override
  void dispose() {
    _speech.stop();
    _controller.dispose();
    _scrollController.dispose();
    _inputFocusNode.dispose();
    super.dispose();
  }

  /// This month's budget and what has been spent against it, measured on
  /// the budget's own basis so the assistant quotes the number the budget
  /// screen shows.
  static ({double total, double spent, double outside, double projected})
      monthBudget(BuildContext context) {
    final transactionProvider =
        Provider.of<TransactionProvider>(context, listen: false);
    final budgetProvider =
        Provider.of<MonthlyBudgetProvider>(context, listen: false);
    final categoryProvider =
        Provider.of<CategoryProvider>(context, listen: false);

    final now = DateTime.now();
    final monthStart = BudgetPeriod.startOfMonth(now);
    final monthEnd = BudgetPeriod.endOfMonth(now);
    final monthKey = BudgetPeriod.keyFor(now);
    final total = budgetProvider.effectiveTotalBudget(monthKey);
    final budgetedCategoryIds = BudgetScopeSummary.budgetedCategoryIds(
      categories: categoryProvider.categories,
      budgetFor: (name) => budgetProvider.getBudget(name, monthKey),
    );
    BudgetScopeSummary inScope(List<Transaction> expenses) =>
        BudgetScopeSummary.compute(
          monthExpenses: expenses,
          amountOf: transactionProvider.baseAmount,
          scope: budgetProvider.getScope(monthKey),
          budgetedCategoryIds: budgetedCategoryIds,
        );
    final summary = inScope(transactionProvider.transactions
        .where((t) =>
            t.isExpense &&
            !t.excludedFromTotals &&
            !t.date.isBefore(monthStart) &&
            !t.date.isAfter(monthEnd))
        .toList());
    // The Home card's month-end estimate, so both give the same verdict.
    final projection = BudgetProjection.compute(
      monthExpensesToDate: summary.countedExpenses,
      upcomingRecurring:
          inScope(transactionProvider.allUpcomingTransactions).countedExpenses,
      amountOf: transactionProvider.baseAmount,
      selectedMonth: now,
      totalBudget: total,
    );
    return (
      total: total,
      spent: summary.countedSpent,
      outside: summary.unbudgetedSpent,
      projected: projection.projected,
    );
  }

  Future<void> _send() async {
    final text = _controller.text.trim();
    if (text.isEmpty) return;
    if (Provider.of<AiAssistantProvider>(context, listen: false).isLoading) {
      return;
    }
    _controller.clear();

    final settings = Provider.of<SettingsProvider>(context, listen: false);
    final categoryProvider =
        Provider.of<CategoryProvider>(context, listen: false);
    final accountProvider =
        Provider.of<AccountProvider>(context, listen: false);
    final aiProvider = Provider.of<AiAssistantProvider>(context, listen: false);
    final transactionProvider =
        Provider.of<TransactionProvider>(context, listen: false);
    final budget = monthBudget(context);

    _scrollToBottom();
    await aiProvider.submitMessage(
      message: text,
      aiEnabled: settings.aiAssistantEnabled,
      functionUrl: settings.aiFunctionUrl,
      currencySymbol: settings.currencySymbol,
      currencyCode: settings.currencyCode,
      categories: categoryProvider.categories,
      accounts: accountProvider.accounts,
      transactionProvider: transactionProvider,
      budgetTotal: budget.total,
      budgetSpent: budget.spent,
      budgetOutside: budget.outside,
      budgetProjected: budget.projected,
    );

    _scrollToBottom();
  }

  void _submitPrompt(String prompt) {
    _controller.text = prompt;
    _send();
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollController.hasClients) return;
      final messages = context.read<AiAssistantProvider>().messages;
      // A long review is read from its top: the question goes to the top of
      // the screen with the answer under it.
      if (messages.length > 1 && messages.last.text.length > 400) {
        final question =
            _rowKeys[messages[messages.length - 2]]?.currentContext;
        if (question != null) {
          Scrollable.ensureVisible(question,
              duration: AppDurations.fast, curve: Curves.easeOutCubic);
          return;
        }
      }
      _scrollController.animateTo(
        _scrollController.position.maxScrollExtent,
        duration: AppDurations.fast,
        curve: Curves.easeOutCubic,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.appBackground,
      appBar: AppBar(
        backgroundColor: context.appBackground,
        elevation: 0,
        title: Consumer2<SettingsProvider, AiAssistantProvider>(
          builder: (context, settings, ai, _) {
            // The monthly allowance used to be invisible until the moment it
            // ran out. Below a fifth left, say so here.
            final left = ai.creditsRemaining;
            final notice = !settings.aiAssistantEnabled
                ? null
                : left != null && left <= 20
                    ? '$left cloud AI request${left == 1 ? '' : 's'} left this month'
                    : ai.cloudUnreachable
                        ? 'Cloud AI unreachable · basics still work'
                        : null;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Assistant'),
                if (notice != null)
                  Text(
                    notice,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyles.caption
                        .copyWith(color: AppColors.warning),
                  ),
              ],
            );
          },
        ),
        actions: [
          Consumer<AiAssistantProvider>(
            builder: (context, ai, _) => ai.messages.isEmpty
                ? const SizedBox.shrink()
                : IconButton(
                    tooltip: 'New chat',
                    icon: const Icon(Icons.add_comment_outlined),
                    onPressed: ai.isLoading ? null : ai.clearMessages,
                  ),
          ),
          Consumer<SettingsProvider>(
            builder: (context, settings, _) => PopupMenuButton<String>(
              tooltip: 'More',
              icon: const Icon(Icons.more_vert_rounded),
              onSelected: (value) {
                switch (value) {
                  case 'cloud':
                    settings.toggleAiAssistant(!settings.aiAssistantEnabled);
                  case 'help':
                    _submitPrompt('Help');
                }
              },
              itemBuilder: (context) => [
                CheckedPopupMenuItem(
                  value: 'cloud',
                  checked: settings.aiAssistantEnabled,
                  child: const Text('Cloud AI for wording I miss'),
                ),
                const PopupMenuItem(
                  value: 'help',
                  child: ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(Icons.help_outline_rounded),
                    title: Text('What can I ask?'),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: Consumer<AiAssistantProvider>(
            builder: (context, provider, _) => Column(
              children: [
                Expanded(
                  child: provider.messages.isEmpty
                      ? _buildEmptyState(context)
                      : Stack(
                          fit: StackFit.expand,
                          children: [
                            NotificationListener<Notification>(
                              onNotification: _onChatMoved,
                              child: _buildConversation(context, provider),
                            ),
                            if (_awayFromEnd)
                              Container(
                                alignment: Alignment.bottomCenter,
                                padding: const EdgeInsets.only(bottom: 4),
                                child: IconButton.filledTonal(
                                  tooltip: 'Go to latest',
                                  icon: const Icon(Icons.arrow_downward_rounded,
                                      size: 20),
                                  onPressed: () => _scrollController.animateTo(
                                    _scrollController.position.maxScrollExtent,
                                    duration: AppDurations.fast,
                                    curve: Curves.easeOutCubic,
                                  ),
                                ),
                              ),
                          ],
                        ),
                ),
                _buildComposer(context, provider),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// A greeting and a few things to tap, like other chat apps. The rest of
  /// what it can do is one tap away, in "What can you do?".
  Widget _buildEmptyState(BuildContext context) {
    final settings = context.watch<SettingsProvider>();
    final ex = AiAssistantProvider.examplesFor(settings.currencyCode);
    // With an empty ledger most questions answer "nothing recorded", so a
    // new user starts with logging.
    final isNew = context.watch<TransactionProvider>().transactions.isEmpty;
    final prompts = [
      if (isNew) (Icons.add_rounded, 'Lunch ${ex.lunch} yesterday'),
      if (!isNew)
        (Icons.receipt_long_outlined, 'How much did I spend this week?'),
      (Icons.account_balance_wallet_outlined, 'How\'s my budget?'),
      (Icons.add_rounded, 'Coffee ${ex.coffee}'),
      (Icons.auto_awesome_outlined, 'What can you do?'),
    ];

    return LayoutBuilder(
      builder: (context, box) => SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: box.maxHeight),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const SizedBox.shrink(),
              Padding(
                padding: const EdgeInsets.symmetric(
                    horizontal: 16, vertical: AppDimensions.spacing24),
                child: Text(
                  'What can I help with?',
                  textAlign: TextAlign.center,
                  style: AppTextStyles.h2.copyWith(color: context.textPrimary),
                ),
              ),
              Column(
                children: [
                  for (final (icon, label) in prompts)
                    ListTile(
                      onTap: () => _submitPrompt(label),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16)),
                      minTileHeight: 48,
                      horizontalTitleGap: 12,
                      leading:
                          Icon(icon, size: 22, color: context.textSecondary),
                      title: Text(
                        label,
                        style: _chatText.copyWith(color: context.textPrimary),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildConversation(
    BuildContext context,
    AiAssistantProvider provider,
  ) {
    // ponytail: every row is built, so scrolling lands exactly; go back to a
    // lazy list if chats ever run to hundreds of messages.
    return SingleChildScrollView(
      controller: _scrollController,
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final message in provider.messages)
            _buildRow(context, message, provider),
          if (provider.isLoading)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Semantics(
                  label: 'Thinking',
                  child: _TypingDots(color: context.textSecondary),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildRow(
    BuildContext context,
    AiAssistantMessage message,
    AiAssistantProvider provider,
  ) {
    final content = KeyedSubtree(
      key: _rowKeys[message] ??= GlobalKey(),
      child: message.role == AiMessageRole.user
          ? _buildUserMessage(context, message)
          : _buildReply(
              context,
              message,
              provider,
              isLast: identical(message, provider.messages.last),
            ),
    );

    // Animate only a message that has just arrived.
    final isRecent =
        DateTime.now().difference(message.createdAt).inMilliseconds < 400;
    if (!isRecent || MediaQuery.of(context).disableAnimations) return content;

    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 280),
      curve: Curves.easeOutCubic,
      builder: (context, value, child) => Opacity(
        opacity: value,
        child: Transform.translate(
          offset: Offset(0, 12 * (1 - value)),
          child: child,
        ),
      ),
      child: content,
    );
  }

  void _copy(AiAssistantMessage message) {
    HapticFeedback.selectionClick();
    Clipboard.setData(ClipboardData(text: message.text.replaceAll('**', '')));
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(
        content: Text('Copied'),
        duration: Duration(seconds: 1),
      ));
  }

  Widget _buildUserMessage(BuildContext context, AiAssistantMessage message) {
    return LayoutBuilder(
      builder: (context, box) => Align(
        alignment: Alignment.centerRight,
        child: Container(
          margin: const EdgeInsets.symmetric(vertical: 12),
          constraints: BoxConstraints(maxWidth: box.maxWidth * 0.8),
          child: Material(
            color: context.appAccentSurface,
            borderRadius: BorderRadius.circular(22),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onLongPress: () => _copy(message),
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                child: Text(
                  message.text,
                  style: _chatText.copyWith(color: context.textPrimary),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// A reply is plain text on the page, the full width of the chat.
  Widget _buildReply(
    BuildContext context,
    AiAssistantMessage message,
    AiAssistantProvider provider, {
    required bool isLast,
  }) {
    final showDraft =
        message.transactionDraft != null && provider.pendingDraft != null;
    final showSuggestions = isLast &&
        !provider.isLoading &&
        message.suggestions.isNotEmpty &&
        provider.pendingDraft == null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 4),
        _MessageText(
          message.text,
          style: _chatText.copyWith(color: context.textPrimary),
        ),
        if (message.more != null)
          TextButton(
            style: TextButton.styleFrom(
              padding: EdgeInsets.zero,
              minimumSize: const Size(0, 48),
            ),
            onPressed: () => provider.showMore(message),
            child: Text(
              'Show ${'\n'.allMatches(message.more!).length + 1} more',
            ),
          ),
        if (showDraft)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 12),
            child: _TransactionDraftCard(),
          )
        else
          // Pulled left so the icon, not its touch area, lines up with the text.
          Transform.translate(
            offset: const Offset(-15, 0),
            child: IconButton(
              tooltip: 'Copy',
              icon: Icon(Icons.copy_rounded,
                  size: 18, color: context.textSecondary),
              onPressed: () => _copy(message),
            ),
          ),
        if (showSuggestions)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Wrap(
              spacing: 8, // rows are already apart by the 48dp touch areas
              children: [
                for (final chip in message.suggestions)
                  _SuggestionChip(
                    label: chip,
                    onTap: () {
                      if (chip == AiAssistantProvider.openChartsChip &&
                          widget.onOpenCharts != null) {
                        widget.onOpenCharts!();
                      } else {
                        _submitPrompt(chip);
                      }
                    },
                  ),
              ],
            ),
          ),
      ],
    );
  }

  /// One rounded box holding the text, the microphone and Send.
  Widget _buildComposer(BuildContext context, AiAssistantProvider provider) {
    final colorScheme = Theme.of(context).colorScheme;
    final settings = context.watch<SettingsProvider>();
    final canSend = _hasText && !provider.isLoading;

    return SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.fromLTRB(
            12, 4, 12, 12 + (widget.reserveBottomNavigationSpace ? 16 : 0)),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AnimatedContainer(
              duration: AppDurations.fast,
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(
                color: context.appSurface,
                borderRadius: BorderRadius.circular(28),
                border: Border.all(
                  color: _isListening
                      ? AppColors.negative.withValues(alpha: 0.6)
                      : context.appBorder,
                ),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    child: TextField(
                      controller: _controller,
                      focusNode: _inputFocusNode,
                      minLines: 1,
                      maxLines: 5,
                      textCapitalization: TextCapitalization.sentences,
                      textInputAction: TextInputAction.send,
                      onSubmitted: (_) => _send(),
                      style: _chatText.copyWith(color: context.textPrimary),
                      decoration: InputDecoration(
                        hintText: _isListening
                            ? 'Listening…'
                            : 'Ask or add an expense',
                        // One line, ellipsized: under Inter's wider metrics
                        // the hint wrapped and grew the bar.
                        hintMaxLines: 1,
                        hintStyle: _chatText.copyWith(
                          color: _isListening
                              ? AppColors.negative
                              : context.textSecondary,
                        ),
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        filled: false,
                        isDense: true,
                        contentPadding:
                            const EdgeInsets.fromLTRB(16, 13, 8, 13),
                      ),
                    ),
                  ),
                  // Voice input: tap to speak, the transcript auto-sends.
                  _PulsingMic(
                    listening: _isListening,
                    onTap: _toggleListening,
                  ),
                  IconButton.filled(
                    onPressed: canSend ? _send : null,
                    tooltip: 'Send',
                    style: IconButton.styleFrom(
                      fixedSize: const Size.square(40),
                      minimumSize: const Size.square(40),
                      backgroundColor: colorScheme.primary,
                      foregroundColor: colorScheme.onPrimary,
                    ),
                    icon: const Icon(Icons.arrow_upward_rounded, size: 22),
                  ),
                ],
              ),
            ),
            if (provider.messages.isEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                child: Text(
                  settings.aiAssistantEnabled
                      ? 'Nothing is saved until you tap Save.'
                      : 'Works on this device. Nothing is saved until you tap Save.',
                  textAlign: TextAlign.center,
                  style: AppTextStyles.bodySmall
                      .copyWith(color: context.textSecondary),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Reading size for the chat: a step up from the app's 14, as replies are
/// read as prose rather than scanned.
const _chatText = TextStyle(
  fontFamily: 'Inter', // list tiles would swap in their own
  fontSize: 16,
  fontWeight: FontWeight.w400,
  height: 1.5,
  letterSpacing: 0,
);

/// Renders `**bold**` spans; everything else is plain text.
class _MessageText extends StatelessWidget {
  final String text;
  final TextStyle style;

  const _MessageText(this.text, {required this.style});

  @override
  Widget build(BuildContext context) {
    final parts = text.split('**');
    if (parts.length < 3) return Text(text, style: style);
    return Text.rich(
      TextSpan(
        style: style,
        children: [
          for (var i = 0; i < parts.length; i++)
            TextSpan(
              text: parts[i],
              style:
                  i.isOdd ? style.copyWith(fontWeight: FontWeight.w800) : null,
            ),
        ],
      ),
    );
  }
}

class _SuggestionChip extends StatelessWidget {
  final String label;
  final VoidCallback onTap;

  const _SuggestionChip({required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return OutlinedButton(
      onPressed: onTap,
      style: OutlinedButton.styleFrom(
        foregroundColor: context.textPrimary,
        side: BorderSide(color: context.appBorder),
        shape: const StadiumBorder(),
        minimumSize: const Size(0, 40),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        textStyle:
            _chatText.copyWith(fontSize: 14, fontWeight: FontWeight.w500),
      ),
      child: Text(label),
    );
  }
}

/// Mic button that breathes while listening.
class _PulsingMic extends StatefulWidget {
  final bool listening;
  final VoidCallback onTap;

  const _PulsingMic({required this.listening, required this.onTap});

  @override
  State<_PulsingMic> createState() => _PulsingMicState();
}

class _PulsingMicState extends State<_PulsingMic>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  );

  @override
  void didUpdateWidget(covariant _PulsingMic oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.listening && !_pulse.isAnimating) {
      _pulse.repeat(reverse: true);
    } else if (!widget.listening) {
      _pulse.stop();
      _pulse.value = 0;
    }
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final color = widget.listening ? AppColors.negative : context.textSecondary;
    return AnimatedBuilder(
      animation: _pulse,
      builder: (context, child) => Container(
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: widget.listening
              ? AppColors.negative.withValues(alpha: 0.10 + 0.15 * _pulse.value)
              : Colors.transparent,
        ),
        child: child,
      ),
      child: IconButton(
        onPressed: widget.onTap,
        tooltip: widget.listening ? 'Stop listening' : 'Speak a command',
        icon: Icon(
          widget.listening ? Icons.mic_rounded : Icons.mic_none_rounded,
          color: color,
          // The tooltip alone didn't reach TalkBack.
          semanticLabel:
              widget.listening ? 'Stop listening' : 'Speak a command',
        ),
      ),
    );
  }
}

/// Three bouncing dots shown while the assistant is thinking — livelier than
/// a spinner. One controller drives all three dots with phase offsets.
class _TypingDots extends StatefulWidget {
  final Color color;

  const _TypingDots({required this.color});

  @override
  State<_TypingDots> createState() => _TypingDotsState();
}

class _TypingDotsState extends State<_TypingDots>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    )..repeat();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: List.generate(3, (index) {
            final phase = (_controller.value - index * 0.18) % 1.0;
            // Rise and fall within the first 60% of the cycle, rest after.
            final t = phase < 0.6 ? phase / 0.6 : 1.0;
            final bounce = t < 0.5
                ? Curves.easeOut.transform(t * 2)
                : Curves.easeIn.transform(2 - t * 2);
            return Padding(
              padding: EdgeInsets.only(right: index == 2 ? 0 : 5),
              child: Transform.translate(
                offset: Offset(0, -4 * bounce),
                child: Container(
                  width: 7,
                  height: 7,
                  decoration: BoxDecoration(
                    color: widget.color.withValues(alpha: 0.45 + 0.55 * bounce),
                    shape: BoxShape.circle,
                  ),
                ),
              ),
            );
          }),
        );
      },
    );
  }
}

/// The expense or income the chat is about to add: what it understood at a
/// glance, with every part tappable to change.
class _TransactionDraftCard extends StatefulWidget {
  const _TransactionDraftCard();

  @override
  State<_TransactionDraftCard> createState() => _TransactionDraftCardState();
}

class _TransactionDraftCardState extends State<_TransactionDraftCard> {
  final TextEditingController _titleController = TextEditingController();
  final TextEditingController _amountController = TextEditingController();
  final FocusNode _titleFocusNode = FocusNode();
  final FocusNode _amountFocusNode = FocusNode();

  @override
  void dispose() {
    _titleController.dispose();
    _amountController.dispose();
    _titleFocusNode.dispose();
    _amountFocusNode.dispose();
    super.dispose();
  }

  void _syncDraftFields(AiTransactionDraft draft) {
    if (!_titleFocusNode.hasFocus && _titleController.text != draft.title) {
      _titleController.text = draft.title;
    }

    final amountText = draft.amount.toStringAsFixed(
      draft.amount.truncateToDouble() == draft.amount ? 0 : 2,
    );
    if (!_amountFocusNode.hasFocus && _amountController.text != amountText) {
      _amountController.text = amountText;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Consumer4<AiAssistantProvider, CategoryProvider, AccountProvider,
        SettingsProvider>(
      builder: (
        context,
        aiProvider,
        categoryProvider,
        accountProvider,
        settings,
        child,
      ) {
        final activeDraft = aiProvider.pendingDraft;
        if (activeDraft == null) {
          return const SizedBox.shrink();
        }
        _syncDraftFields(activeDraft);

        final matchingCategories = categoryProvider.categories
            .where((category) => category.isExpense == activeDraft.isExpense)
            .toList();
        final accounts = accountProvider.accounts;
        final category = matchingCategories
            .where((c) => c.id == activeDraft.categoryId)
            .firstOrNull;
        final account =
            accounts.where((a) => a.id == activeDraft.accountId).firstOrNull;
        final typeColor =
            activeDraft.isExpense ? AppColors.negative : AppColors.positive;
        final titleStyle = AppTextStyles.bodyLarge.copyWith(
          color: context.textPrimary,
          fontWeight: FontWeight.w700,
          letterSpacing: 0,
        );
        final amountStyle = AppTextStyles.h3
            .copyWith(color: typeColor, fontWeight: FontWeight.w700);

        return Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: context.appSurface,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: context.appBorder),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  CircleAvatar(
                    radius: 22,
                    backgroundColor: context.appAccentSurface,
                    child: Image.asset(
                      category?.icon ?? 'assets/categories/other.png',
                      width: 24,
                      height: 24,
                      errorBuilder: (_, __, ___) => Icon(
                          Icons.category_outlined,
                          color: context.textSecondary),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Semantics(
                          label: 'Title',
                          child: TextField(
                            controller: _titleController,
                            focusNode: _titleFocusNode,
                            textInputAction: TextInputAction.next,
                            style: titleStyle,
                            decoration: _plainField('Title', titleStyle),
                            onChanged: aiProvider.updatePendingTitle,
                          ),
                        ),
                        Text(
                          [
                            activeDraft.isExpense ? 'Expense' : 'Income',
                            if (activeDraft.isRecurring) 'Recurring',
                          ].join(' · '),
                          style: AppTextStyles.bodySmall
                              .copyWith(color: context.textSecondary),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(settings.currencySymbol, style: amountStyle),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 130),
                    child: IntrinsicWidth(
                      child: Semantics(
                        label: 'Amount',
                        child: TextField(
                          controller: _amountController,
                          focusNode: _amountFocusNode,
                          keyboardType: const TextInputType.numberWithOptions(
                              decimal: true),
                          textInputAction: TextInputAction.done,
                          style: amountStyle,
                          decoration: _plainField('0', amountStyle),
                          onChanged: (value) {
                            final amount = double.tryParse(
                                value.replaceAll(',', '').trim());
                            if (amount != null) {
                              aiProvider.updatePendingAmount(amount);
                            }
                          },
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                children: [
                  // The account fallback is the default account, which is
                  // what the user wants nine times out of ten: only a guessed
                  // category is worth a warning.
                  PopupMenuButton<int>(
                    tooltip: 'Change category',
                    initialValue: category?.id,
                    onSelected: aiProvider.updatePendingCategory,
                    itemBuilder: (_) => [
                      for (final c in matchingCategories)
                        if (c.id != null)
                          PopupMenuItem(value: c.id, child: Text(c.name)),
                    ],
                    child: _DraftChip(
                      icon: Icons.sell_outlined,
                      label: category == null
                          ? 'Choose category'
                          : activeDraft.needsCategoryReview
                              ? '${category.name}?'
                              : category.name,
                      warn: category == null || activeDraft.needsCategoryReview,
                    ),
                  ),
                  PopupMenuButton<int>(
                    tooltip: 'Change account',
                    initialValue: account?.id,
                    onSelected: aiProvider.updatePendingAccount,
                    itemBuilder: (_) => [
                      for (final a in accounts)
                        if (a.id != null)
                          PopupMenuItem(value: a.id, child: Text(a.name)),
                    ],
                    child: _DraftChip(
                      icon: Icons.account_balance_wallet_outlined,
                      label: account?.name ?? 'Choose account',
                      warn: account == null,
                    ),
                  ),
                  Tooltip(
                    message: 'Change date',
                    child: InkWell(
                      borderRadius: BorderRadius.circular(20),
                      onTap: () async {
                        final picked = await showDatePicker(
                          context: context,
                          initialDate: activeDraft.date,
                          firstDate: DateTime(2000),
                          lastDate:
                              DateTime.now().add(const Duration(days: 3650)),
                        );
                        if (picked != null) {
                          aiProvider.updatePendingDate(picked);
                        }
                      },
                      child: _DraftChip(
                        icon: Icons.calendar_today_outlined,
                        label: DateUtils.isSameDay(
                                activeDraft.date, DateTime.now())
                            ? 'Today'
                            : UtilityFunction.formateDate(activeDraft.date),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: TextButton(
                      onPressed: aiProvider.cancelPendingDraft,
                      style: TextButton.styleFrom(
                        foregroundColor: context.textSecondary,
                        minimumSize:
                            const Size.fromHeight(AppDimensions.buttonHeight),
                        shape: const StadiumBorder(),
                      ),
                      child: const FittedBox(
                          fit: BoxFit.scaleDown, child: Text('Discard')),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    flex: 2,
                    child: FilledButton(
                      onPressed: () async {
                        HapticFeedback.mediumImpact();
                        await aiProvider.confirmPendingDraft(
                          Provider.of<TransactionProvider>(context,
                              listen: false),
                          currencySymbol: settings.currencySymbol,
                          currencyCode: settings.currencyCode,
                        );
                      },
                      style: FilledButton.styleFrom(
                        minimumSize:
                            const Size.fromHeight(AppDimensions.buttonHeight),
                        shape: const StadiumBorder(),
                      ),
                      child: const Text('Save'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Text that can be edited where it stands, without a box around it.
InputDecoration _plainField(String hint, TextStyle style) => InputDecoration(
      hintText: hint,
      hintStyle: style.copyWith(color: style.color?.withValues(alpha: 0.5)),
      border: InputBorder.none,
      enabledBorder: InputBorder.none,
      focusedBorder: InputBorder.none,
      filled: false,
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(vertical: 6),
    );

class _DraftChip extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool warn;

  const _DraftChip({
    required this.icon,
    required this.label,
    this.warn = false,
  });

  @override
  Widget build(BuildContext context) {
    final color = warn ? AppColors.warning : context.textSecondary;
    return ConstrainedBox(
      // A full-size touch area around a smaller pill.
      constraints: const BoxConstraints(minHeight: 48),
      child: Center(
        widthFactor: 1,
        child: Container(
          padding: const EdgeInsets.fromLTRB(12, 8, 6, 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            border:
                Border.all(color: warn ? AppColors.warning : context.appBorder),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 16, color: color),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  label,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyles.bodySmall
                      .copyWith(fontSize: 13, color: context.textPrimary),
                ),
              ),
              Icon(Icons.arrow_drop_down_rounded, size: 20, color: color),
            ],
          ),
        ),
      ),
    );
  }
}
