import '../collections/collections_service.dart';
import 'query_result.dart';

/// A single page returned by a code-addressed Mebabl collection query.
class QueryPage {
  final String collectionCode;
  final List<QueryResult> items;
  final bool hasMore;
  final String? nextPageToken;
  final int? nextOffset;
  final bool isFromCache;

  /// True when an offline query was evaluated over only documents currently cached locally.
  final bool isPartialCache;

  QueryPage({
    required String collectionCode,
    required List<QueryResult> items,
    required this.hasMore,
    required this.nextPageToken,
    required this.nextOffset,
    this.isFromCache = false,
    this.isPartialCache = false,
  }) : collectionCode = CollectionsService.normalizeCollectionCode(
         collectionCode,
       ),
       items = List.unmodifiable(items) {
    if (isPartialCache && !isFromCache) {
      throw ArgumentError(
        'A partial cache query page must be marked as coming from cache.',
      );
    }
    if (nextPageToken != null && nextOffset != null) {
      throw const FormatException(
        'A query page cannot contain both nextPageToken and nextOffset.',
      );
    }
    if (hasMore) {
      final hasToken =
          nextPageToken != null && nextPageToken!.trim().isNotEmpty;
      final hasOffset = nextOffset != null && nextOffset! > 0;
      if (hasToken == hasOffset) {
        throw const FormatException(
          'A query page with hasMore=true must include exactly one valid continuation value.',
        );
      }
    } else if (nextPageToken != null || nextOffset != null) {
      throw const FormatException(
        'A terminal query page cannot include a continuation value.',
      );
    }
    if (nextOffset != null && nextOffset! <= 0) {
      throw const FormatException('nextOffset must be a positive integer.');
    }
  }

  factory QueryPage.fromJson(Map<String, dynamic> json) {
    final rawCollectionCode = json['collectionCode'];
    final rawItems = json['items'];
    final rawHasMore = json['hasMore'];
    final rawToken = json['nextPageToken'];
    final rawNextOffset = json['nextOffset'];

    if (rawCollectionCode is! String || rawCollectionCode.trim().isEmpty) {
      throw const FormatException('Query page collectionCode is invalid.');
    }
    if (rawItems is! List) {
      throw const FormatException('Query page items must be a JSON array.');
    }
    if (rawHasMore is! bool) {
      throw const FormatException('Query page hasMore must be a boolean.');
    }
    if (rawToken != null && rawToken is! String) {
      throw const FormatException(
        'Query page nextPageToken must be a string or null.',
      );
    }
    if (rawNextOffset != null && rawNextOffset is! int) {
      throw const FormatException(
        'Query page nextOffset must be an integer or null.',
      );
    }
    if (json['isFromCache'] != null && json['isFromCache'] is! bool) {
      throw const FormatException('Query page isFromCache must be a boolean.');
    }
    if (json['isPartialCache'] != null && json['isPartialCache'] is! bool) {
      throw const FormatException(
        'Query page isPartialCache must be a boolean.',
      );
    }

    final parsedItems = rawItems
        .map((item) {
          if (item is! Map) {
            throw const FormatException(
              'Every query page item must be a JSON object.',
            );
          }
          try {
            return QueryResult.fromJson(Map<String, dynamic>.from(item));
          } on TypeError {
            throw const FormatException(
              'Every query page item must use string property names.',
            );
          }
        })
        .toList(growable: false);

    final normalizedCollectionCode = _parseCollectionCode(rawCollectionCode);

    return QueryPage(
      collectionCode: normalizedCollectionCode,
      items: parsedItems,
      hasMore: rawHasMore,
      nextPageToken: rawToken as String?,
      nextOffset: rawNextOffset as int?,
      isFromCache: json['isFromCache'] == true,
      isPartialCache: json['isPartialCache'] == true,
    );
  }

  /// Converts a legacy array-only payload for callers migrating from older APIs.
  /// The current Database API always returns a structured page object.
  @Deprecated('The current Database API returns a structured QueryPage object.')
  factory QueryPage.fromLegacyList({
    required String collectionCode,
    required List<dynamic> items,
  }) {
    return QueryPage(
      collectionCode: collectionCode,
      items: items
          .map((item) {
            if (item is! Map) {
              throw const FormatException(
                'Every query result must be a JSON object.',
              );
            }
            return QueryResult.fromJson(Map<String, dynamic>.from(item));
          })
          .toList(growable: false),
      hasMore: false,
      nextPageToken: null,
      nextOffset: null,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'collectionCode': collectionCode,
    'items': items.map((item) => item.toJson()).toList(growable: false),
    'hasMore': hasMore,
    'nextPageToken': nextPageToken,
    'nextOffset': nextOffset,
    'isFromCache': isFromCache,
    'isPartialCache': isPartialCache,
  };

  static String _parseCollectionCode(String value) {
    try {
      return CollectionsService.normalizeCollectionCode(value);
    } on ArgumentError {
      throw const FormatException('Query page collectionCode is invalid.');
    }
  }

  QueryPage asFromCache() => QueryPage(
    collectionCode: collectionCode,
    items: items
        .map(
          (item) => QueryResult(
            id: item.id,
            key: item.key,
            data: item.data,
            version: item.version,
            createdAt: item.createdAt,
            updatedAt: item.updatedAt,
            isFromCache: true,
            hasPendingWrites: item.hasPendingWrites,
          ),
        )
        .toList(growable: false),
    hasMore: hasMore,
    nextPageToken: nextPageToken,
    nextOffset: nextOffset,
    isFromCache: true,
    isPartialCache: isPartialCache,
  );

  bool get isEmpty => items.isEmpty;
  bool get isNotEmpty => items.isNotEmpty;
  int get length => items.length;
}
