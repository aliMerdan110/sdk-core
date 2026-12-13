import '../documents/document.dart';
import 'query_filter.dart';
import 'query_operator.dart';
import 'query_page.dart';
import 'query_request.dart';
import 'query_result.dart';

/// Evaluates a query over documents already present in the local cache.
///
/// This is explicitly a partial offline view: the cache only contains documents
/// previously fetched or written by this client and is not proof that the whole
/// server collection has been downloaded. The returned page therefore sets
/// [QueryPage.isPartialCache] to true and never advertises another server page.
class LocalQueryEvaluator {
  const LocalQueryEvaluator._();

  static QueryPage evaluate({
    required QueryRequest request,
    required List<Document> documents,
  }) {
    request.validate();
    if (request.pageToken != null) {
      throw UnsupportedError(
        'Opaque server cursor tokens cannot be evaluated against a partial local cache.',
      );
    }
    final search = request.search?.trim();
    var matched = documents
        .where(
          (document) =>
              request.filters.every(
                (filter) => _matches(document.data, filter),
              ) &&
              (search == null ||
                  search.isEmpty ||
                  document.key.contains(search)),
        )
        .toList(growable: true);

    _sort(matched, request);

    final start = request.offset.clamp(0, matched.length).toInt();
    final end = (start + request.limit).clamp(start, matched.length).toInt();
    final items = matched
        .sublist(start, end)
        .map(
          (document) => QueryResult(
            id: document.id,
            key: document.key,
            data: document.data,
            version: document.version,
            createdAt: document.createdAt,
            updatedAt: document.updatedAt,
            isFromCache: true,
            hasPendingWrites: document.hasPendingWrites,
          ),
        )
        .toList(growable: false);

    return QueryPage(
      collectionCode: request.normalizedCollectionCode,
      items: items,
      hasMore: false,
      nextPageToken: null,
      nextOffset: null,
      isFromCache: true,
      isPartialCache: true,
    );
  }

  static bool _matches(Map<String, dynamic> data, QueryFilter filter) {
    final lookup = _readPath(data, filter.field);
    if (!lookup.exists) return false;
    final actual = lookup.value;
    final expected = filter.value;

    switch (filter.operator) {
      case QueryOperator.equal:
        return _jsonEquals(actual, expected);
      case QueryOperator.notEqual:
        if (expected == null) return actual != null;
        return _sameScalarType(actual, expected) &&
            !_jsonEquals(actual, expected);
      case QueryOperator.greaterThan:
        return actual is num && expected is num && actual > expected;
      case QueryOperator.greaterThanOrEqual:
        return actual is num && expected is num && actual >= expected;
      case QueryOperator.lessThan:
        return actual is num && expected is num && actual < expected;
      case QueryOperator.lessThanOrEqual:
        return actual is num && expected is num && actual <= expected;
      case QueryOperator.contains:
        return actual is String &&
            expected is String &&
            actual.contains(expected);
      case QueryOperator.startsWith:
        return actual is String &&
            expected is String &&
            actual.startsWith(expected);
      case QueryOperator.endsWith:
        return actual is String &&
            expected is String &&
            actual.endsWith(expected);
      case QueryOperator.arrayContains:
        return actual is List &&
            actual.any((item) => _jsonEquals(item, expected));
      case QueryOperator.arrayContainsAny:
        if (actual is! List || expected is! List) return false;
        return actual.any(
          (item) => expected.any((candidate) => _jsonEquals(item, candidate)),
        );
      case QueryOperator.inList:
        return expected is List &&
            expected.any((candidate) => _jsonEquals(actual, candidate));
      case QueryOperator.notIn:
        if (actual == null || !_isScalar(actual) || expected is! List) {
          return false;
        }
        return !expected.any((candidate) => _jsonEquals(actual, candidate));
    }
  }

  static _PathLookup _readPath(Map<String, dynamic> data, String path) {
    Object? current = data;
    for (final segment in path.trim().split('.')) {
      if (current is! Map || !current.containsKey(segment)) {
        return const _PathLookup(false, null);
      }
      current = current[segment];
    }
    return _PathLookup(true, current);
  }

  static bool _isScalar(Object? value) =>
      value == null || value is String || value is num || value is bool;

  static bool _sameScalarType(Object? left, Object? right) {
    if (left is num && right is num) return true;
    return left.runtimeType == right.runtimeType;
  }

  static bool _jsonEquals(Object? left, Object? right) {
    if (left is num && right is num) return left == right;
    if (left is List && right is List) {
      if (left.length != right.length) return false;
      for (var index = 0; index < left.length; index++) {
        if (!_jsonEquals(left[index], right[index])) return false;
      }
      return true;
    }
    if (left is Map && right is Map) {
      if (left.length != right.length) return false;
      for (final key in left.keys) {
        if (!right.containsKey(key) || !_jsonEquals(left[key], right[key])) {
          return false;
        }
      }
      return true;
    }
    return left == right;
  }

  static void _sort(List<Document> documents, QueryRequest request) {
    if (request.sorts.isEmpty) {
      documents.sort((left, right) {
        final created = right.createdAt.compareTo(left.createdAt);
        return created != 0 ? created : right.id.compareTo(left.id);
      });
      return;
    }

    documents.sort((left, right) {
      for (final sort in request.sorts) {
        final comparison = _compareSortValue(
          _sortValue(left, sort.field),
          _sortValue(right, sort.field),
        );
        if (comparison != 0) {
          return sort.direction.name == 'desc' ? -comparison : comparison;
        }
      }
      return left.id.compareTo(right.id);
    });
  }

  static Object? _sortValue(Document document, String field) {
    switch (field.trim().toLowerCase()) {
      case 'createdat':
        return document.createdAt;
      case 'updatedat':
        return document.updatedAt;
      case 'key':
        return document.key;
      case 'version':
        return document.version;
      default:
        throw ArgumentError('Unsupported sort field "$field".');
    }
  }

  static int _compareSortValue(Object? left, Object? right) {
    if (left == null && right == null) return 0;
    if (left == null) return 1;
    if (right == null) return -1;
    if (left is DateTime && right is DateTime) return left.compareTo(right);
    if (left is num && right is num) return left.compareTo(right);
    if (left is String && right is String) return left.compareTo(right);
    return left.toString().compareTo(right.toString());
  }
}

class _PathLookup {
  final bool exists;
  final Object? value;
  const _PathLookup(this.exists, this.value);
}
