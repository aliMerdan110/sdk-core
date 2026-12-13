import '../query/query_page.dart';
import '../query/query_result.dart';

/// One point-in-time result of a watched Database query.
/// Each change invalidates the current page and triggers a fresh HTTP query;
/// the SDK never attempts to locally reproduce backend filtering or security.
class QuerySnapshot {
  final QueryPage page;
  final bool isInitial;
  final String? eventId;

  const QuerySnapshot({
    required this.page,
    required this.isInitial,
    this.eventId,
  });

  List<QueryResult> get items => page.items;
  bool get isEmpty => page.isEmpty;
  bool get isNotEmpty => page.isNotEmpty;
  int get length => page.length;
  bool get isFromCache => page.isFromCache;
}
