import '../collections/collections_service.dart';
import '../common/database_contract_validation.dart';
import 'query_filter.dart';
import 'query_operator.dart';
import 'query_sort.dart';

/// Query options for a collection addressed by its stable collection code.
///
/// Project, application, and user scope are derived from the authenticated
/// token and are never accepted from this request.
class QueryRequest {
  static const int defaultPageSize = 50;
  static const int maximumPageSize = 100;
  static const int maximumOffset = 100000;
  static const int maximumFilters = 20;
  static const int maximumSorts = 5;
  static const int maximumSearchLength = 200;
  static const int maximumPageTokenLength = 4096;
  static const int maximumDisjunctions = 30;

  final String collectionCode;
  final List<QueryFilter> filters;
  final List<QuerySort> sorts;
  final int offset;
  final int limit;
  final String? search;
  final List<String> select;
  final String? pageToken;

  const QueryRequest({
    required this.collectionCode,
    this.filters = const [],
    this.sorts = const [],
    this.offset = 0,
    this.limit = defaultPageSize,
    this.search,
    this.select = const [],
    this.pageToken,
  });

  QueryRequest copyWith({
    String? collectionCode,
    List<QueryFilter>? filters,
    List<QuerySort>? sorts,
    int? offset,
    int? limit,
    String? search,
    List<String>? select,
    String? pageToken,
    bool clearPageToken = false,
  }) {
    return QueryRequest(
      collectionCode: collectionCode ?? this.collectionCode,
      filters: filters ?? this.filters,
      sorts: sorts ?? this.sorts,
      offset: offset ?? this.offset,
      limit: limit ?? this.limit,
      search: search ?? this.search,
      select: select ?? this.select,
      pageToken: clearPageToken ? null : (pageToken ?? this.pageToken),
    );
  }

  /// Serializes only query constraints; collectionCode is carried by the URL.
  Map<String, dynamic> toJson() {
    validate();

    return <String, dynamic>{
      'filters': filters
          .map((filter) => filter.toJson())
          .toList(growable: false),
      'sorts': sorts.map((sort) => sort.toJson()).toList(growable: false),
      'offset': offset,
      'limit': limit,
      'search': search?.trim(),
      'select': select,
      if (pageToken != null) 'pageToken': pageToken,
    };
  }

  String get normalizedCollectionCode =>
      CollectionsService.normalizeCollectionCode(collectionCode);

  void validate() {
    normalizedCollectionCode;

    if (offset < 0 || offset > maximumOffset) {
      throw ArgumentError.value(
        offset,
        'offset',
        'Must be between 0 and $maximumOffset.',
      );
    }
    if (limit < 1 || limit > maximumPageSize) {
      throw ArgumentError.value(
        limit,
        'limit',
        'Must be between 1 and $maximumPageSize.',
      );
    }
    if (filters.length > maximumFilters) {
      throw ArgumentError(
        'A query cannot contain more than $maximumFilters filters.',
      );
    }
    if (sorts.length > maximumSorts) {
      throw ArgumentError(
        'A query cannot contain more than $maximumSorts sort fields.',
      );
    }
    if (search != null && search!.trim().length > maximumSearchLength) {
      throw ArgumentError(
        'search cannot exceed $maximumSearchLength characters.',
      );
    }
    if (select.isNotEmpty) {
      throw UnsupportedError(
        'Field projection is not supported by the current query response contract.',
      );
    }
    if (pageToken != null) {
      if (!DatabaseContractValidation.isValidPageToken(pageToken)) {
        throw ArgumentError.value(
          pageToken,
          'pageToken',
          'Must be a non-empty URL-safe Base64 token without padding.',
        );
      }
      if (pageToken!.length > maximumPageTokenLength) {
        throw ArgumentError(
          'pageToken cannot exceed $maximumPageTokenLength characters.',
        );
      }
      if (offset != 0 || sorts.isNotEmpty) {
        throw ArgumentError(
          'pageToken requires offset=0 and the default sort.',
        );
      }
    }

    var disjunctions = 1;
    for (final filter in filters) {
      filter.validate();
      if (filter.operator == QueryOperator.inList ||
          filter.operator == QueryOperator.arrayContainsAny) {
        final operands = filter.value as List;
        disjunctions *= operands.length;
        if (disjunctions > maximumDisjunctions) {
          throw ArgumentError(
            'The query expands to more than $maximumDisjunctions disjunctions. Reduce In and ArrayContainsAny combinations.',
          );
        }
      }
    }
    for (final sort in sorts) {
      sort.validate();
    }
  }
}
