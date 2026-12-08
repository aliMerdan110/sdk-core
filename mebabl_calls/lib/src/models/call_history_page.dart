import 'call_session.dart';

class MebablCallHistoryPage {
  final List<MebablCallSession> items;
  final int total;
  final int offset;
  final int limit;

  const MebablCallHistoryPage({
    required this.items,
    required this.total,
    required this.offset,
    required this.limit,
  });

  bool get hasMore => offset + items.length < total;

  factory MebablCallHistoryPage.fromJson(Object? source) {
    final json = _asMap(source);
    final rawItems = json['items'];
    if (rawItems is! List) {
      throw const FormatException(
        'The call history response has no items array.',
      );
    }
    return MebablCallHistoryPage(
      items: rawItems.map(MebablCallSession.fromJson).toList(growable: false),
      total: _intValue(json['total']) ?? 0,
      offset: _intValue(json['offset']) ?? 0,
      limit: _intValue(json['limit']) ?? rawItems.length,
    );
  }
}

Map<String, dynamic> _asMap(Object? source) {
  if (source is Map<String, dynamic>) return source;
  if (source is Map) return Map<String, dynamic>.from(source);
  throw const FormatException('Invalid call history response.');
}

int? _intValue(Object? value) =>
    value is num ? value.toInt() : int.tryParse(value?.toString() ?? '');
