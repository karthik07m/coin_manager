import 'ai_intent.dart';

enum AiMessageRole {
  user,
  assistant,
}

class AiAssistantMessage {
  final AiMessageRole role;
  final String text;
  final DateTime createdAt;
  final AiTransactionDraft? transactionDraft;

  /// Tappable follow-up prompts shown under the newest assistant message.
  final List<String> suggestions;

  /// Rows of a long list folded away until the user taps "Show N more".
  final String? more;

  /// Marks where [more] starts in a reply's text. Replies used to end in an
  /// "…and 7 more." that nothing could open.
  static const moreSeparator = '\u001F';

  const AiAssistantMessage({
    required this.role,
    required this.text,
    required this.createdAt,
    this.transactionDraft,
    this.suggestions = const [],
    this.more,
  });

  factory AiAssistantMessage.user(String text) {
    return AiAssistantMessage(
      role: AiMessageRole.user,
      text: text,
      createdAt: DateTime.now(),
    );
  }

  factory AiAssistantMessage.assistant(
    String text, {
    AiTransactionDraft? transactionDraft,
    List<String> suggestions = const [],
  }) {
    final cut = text.indexOf(moreSeparator);
    return AiAssistantMessage(
      role: AiMessageRole.assistant,
      text: cut < 0 ? text : text.substring(0, cut).trimRight(),
      createdAt: DateTime.now(),
      transactionDraft: transactionDraft,
      suggestions: suggestions,
      more: cut < 0 ? null : text.substring(cut + 1),
    );
  }
}
