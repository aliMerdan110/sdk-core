import 'dart:convert';

import 'package:mebabl_core/mebabl_core.dart';

import '../collections/collections_service.dart';
import 'query_page.dart';
import 'local_query_evaluator.dart';
import 'query_request.dart';
import '../realtime/database_realtime_client.dart';
import '../realtime/query_snapshot.dart';
import '../documents/document.dart';
import '../offline/database_offline_engine.dart';

/// Executes project-scoped queries using stable collection codes.
class QueryService {
  final MebablCore core;
  final DatabaseRealtimeClient _realtime;
  final bool _ownsRealtime;
  final DatabaseOfflineEngine? offline;

  QueryService({
    required this.core,
    DatabaseRealtimeClient? realtime,
    this.offline,
  }) : _realtime = realtime ?? DatabaseRealtimeClient(core: core),
       _ownsRealtime = realtime == null;

  /// Watches a query by subscribing to collection invalidations and rerunning
  /// the exact backend query. Filtering, sorting, pagination and Security Rules
  /// therefore remain authoritative on the server.
  Stream<QuerySnapshot> watch(
    QueryRequest request, {
    bool publicApplication = false,
    Duration debounce = const Duration(milliseconds: 80),
  }) async* {
    request.validate();
    // The first read goes through the same network-first path as execute():
    // cached results are returned only for transport failures. An authorization
    // denial is never hidden by a stale local query page.
    try {
      final initial = await execute(
        request,
        publicApplication: publicApplication,
      );
      yield QuerySnapshot(page: initial, isInitial: true);
    } on MebablException catch (error) {
      if (!error.isNetworkError && !error.isTimeout) rethrow;
      // If there is no cached page, keep the listener alive so its SignalR
      // connection can retry when connectivity returns.
    }

    var realtimeReadCount = 0;
    await for (final snapshot in _realtime.watchQuery(
      collectionCode: request.normalizedCollectionCode,
      publicApplication: publicApplication,
      debounce: debounce,
      execute: () async {
        if (realtimeReadCount++ > 0 && !publicApplication) {
          await offline?.invalidateCachedQueries(
            request.normalizedCollectionCode,
          );
        }
        return execute(request, publicApplication: publicApplication);
      },
    )) {
      yield snapshot;
    }
  }

  Future<void> dispose() async {
    if (_ownsRealtime) await _realtime.dispose();
  }

  /// Executes a query under the published `list` rule.
  ///
  /// [publicApplication] selects the limited Public Application JWT. The
  /// server applies Account/document access constraints before pagination;
  /// this flag does not bypass Database Security Rules.
  Future<QueryPage> execute(
    QueryRequest request, {
    bool publicApplication = false,
  }) async {
    request.validate();
    final code = request.normalizedCollectionCode;
    try {
      final response = await core.http.post(
        '/api/sdk/data/collections/by-code/${Uri.encodeComponent(code)}/query',
        data: request.toJson(),
        authMode: publicApplication
            ? MebablAuthMode.application
            : MebablAuthMode.user,
      );

      final data = response.data;
      if (data is! Map) {
        throw const FormatException(
          'Query response must be a JSON page object.',
        );
      }
      final Map<String, dynamic> responseJson;
      try {
        responseJson = Map<String, dynamic>.from(data);
      } on TypeError {
        throw const FormatException(
          'Query response must use string property names.',
        );
      }
      final page = QueryPage.fromJson(responseJson);
      if (CollectionsService.normalizeCollectionCode(page.collectionCode) !=
          code) {
        throw const FormatException(
          'Query response collectionCode does not match the requested collection.',
        );
      }
      final engine = offline;
      if (engine != null && !publicApplication) {
        try {
          await engine.cacheServerDocuments(
            code,
            page.items.map(
              (item) => Document(
                id: item.id,
                key: item.key,
                data: item.data,
                version: item.version,
                createdAt: item.createdAt,
                updatedAt: item.updatedAt,
              ),
            ),
          );
          await engine.cacheQuery(
            code,
            _cacheKey(request, publicApplication: false),
            page,
          );
        } catch (_) {
          // Local persistence is best-effort and never invalidates a successful query.
        }
      }
      return page;
    } on MebablException catch (error) {
      if (offline != null &&
          !publicApplication &&
          (error.isNetworkError || error.isTimeout)) {
        final cached = await offline!.getCachedQuery(
          code,
          _cacheKey(request, publicApplication: false),
        );
        if (cached != null) return cached;
        if (request.pageToken != null) rethrow;

        // If this exact query page has not been cached, evaluate the same
        // constraints over locally cached documents. This result is explicitly
        // marked partial because the SDK does not know that the full collection
        // has been downloaded to this device.
        final cachedDocuments = await offline!.getCachedDocuments(
          collectionCode: code,
        );
        return LocalQueryEvaluator.evaluate(
          request: request,
          documents: cachedDocuments,
        );
      }
      rethrow;
    }
  }

  String _cacheKey(QueryRequest request, {required bool publicApplication}) =>
      base64Url
          .encode(
            utf8.encode(
              jsonEncode(<String, dynamic>{
                'collectionCode': request.normalizedCollectionCode,
                'request': request.toJson(),
                'publicApplication': publicApplication,
              }),
            ),
          )
          .replaceAll('=', '');

  /// Fetches the next page using the same user or public Application context
  /// selected for the first page.
  Future<QueryPage> executeNext({
    required QueryRequest request,
    required QueryPage previousPage,
    bool publicApplication = false,
  }) {
    final code = CollectionsService.normalizeCollectionCode(
      request.collectionCode,
    );
    if (code != previousPage.collectionCode) {
      throw ArgumentError(
        'The page does not belong to the requested collection.',
      );
    }
    if (!previousPage.hasMore) {
      throw StateError('There are no more query pages to fetch.');
    }

    final token = previousPage.nextPageToken;
    if (token != null) {
      return execute(
        request.copyWith(offset: 0, pageToken: token),
        publicApplication: publicApplication,
      );
    }

    final nextOffset = previousPage.nextOffset;
    if (nextOffset != null) {
      return execute(
        request.copyWith(offset: nextOffset, clearPageToken: true),
        publicApplication: publicApplication,
      );
    }

    throw const FormatException(
      'The query response indicates more data but contains no continuation value.',
    );
  }
}
