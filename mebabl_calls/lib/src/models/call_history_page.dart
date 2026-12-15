import 'call_session.dart';

class MebablCallHistoryPage {
  final List<MebablCallSession> items;
  final bool hasMore;
  final String? nextCursor;

  const MebablCallHistoryPage({
    required this.items,
    required this.hasMore,
    this.nextCursor,
  });

  factory MebablCallHistoryPage.fromJson(Object? source) {
    final json = _asMap(source);
    final rawItems = json['items'];
    if (rawItems is! List) {
      throw const FormatException(
        'The call history response has no items array.',
      );
    }

    final nextCursor = json['nextCursor'] is String
        ? json['nextCursor'] as String
        : null;
    final hasMoreValue = json['hasMore'];
    final hasMore = hasMoreValue is bool ? hasMoreValue : nextCursor != null;

    if (hasMore && (nextCursor == null || nextCursor.isEmpty)) {
      throw const FormatException(
        'A call history page with more items must include nextCursor.',
      );
    }

    return MebablCallHistoryPage(
      items: rawItems.map(MebablCallSession.fromJson).toList(growable: false),
      hasMore: hasMore,
      nextCursor: nextCursor?.isEmpty == true ? null : nextCursor,
    );
  }
}

Map<String, dynamic> _asMap(Object? source) {
  if (source is Map<String, dynamic>) return source;
  if (source is Map) return Map<String, dynamic>.from(source);
  throw const FormatException('Invalid call history response.');
}
