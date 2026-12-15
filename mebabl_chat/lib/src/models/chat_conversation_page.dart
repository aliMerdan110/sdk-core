import 'chat_conversation.dart';
import 'json_helpers.dart';

class MebablChatConversationPage {
  final List<MebablChatConversation> items;
  final bool hasMore;
  final String? nextCursor;

  const MebablChatConversationPage({
    required this.items,
    required this.hasMore,
    this.nextCursor,
  });

  factory MebablChatConversationPage.fromJson(Object? value) {
    final json = asJsonMap(value, 'conversation page');
    final raw = json['items'];
    if (raw is! List) {
      throw const FormatException('Conversation page must contain an items array.');
    }
    if (json['hasMore'] is! bool) {
      throw const FormatException('Conversation page must contain a hasMore boolean.');
    }
    final cursor = optionalString(json, 'nextCursor');
    if (json['hasMore'] == true && (cursor == null || cursor.isEmpty)) {
      throw const FormatException('A non-final conversation page must contain nextCursor.');
    }
    return MebablChatConversationPage(
      items: raw
          .map((item) => MebablChatConversation.fromJson(asJsonMap(item, 'conversation')))
          .toList(growable: false),
      hasMore: json['hasMore'] as bool,
      nextCursor: cursor,
    );
  }
}
