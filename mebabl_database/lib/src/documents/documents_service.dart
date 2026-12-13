import 'dart:async';
import 'dart:convert';

import 'package:mebabl_core/mebabl_core.dart';

import '../collections/collections_service.dart';
import '../common/database_contract_validation.dart';
import 'batch_write_document_operation.dart';
import 'batch_write_documents_response.dart';
import 'document.dart';
import '../realtime/database_realtime_client.dart';
import '../realtime/document_snapshot.dart';
import '../transactions/database_transactions_service.dart';
import '../transactions/database_write_operation.dart';
import '../offline/database_offline_engine.dart';
import '../offline/database_offline_models.dart';
import 'document_field_transform.dart';

/// Accesses documents in project-scoped collections using stable collection
/// codes. Internal Collection GUIDs are never exposed to SDK callers.
///
/// Updates and deletes require the current document version and send it as a
/// strong ETag through `If-Match`.
class DocumentsService {
  static const int _maximumKeyLength = 200;
  static const int maximumBatchOperations = 500;
  static const int maximumBatchPayloadBytes = 1024 * 1024;

  final MebablCore core;
  final DatabaseRealtimeClient _realtime;
  final bool _ownsRealtime;
  final DatabaseOfflineEngine? offline;

  DocumentsService({
    required this.core,
    DatabaseRealtimeClient? realtime,
    this.offline,
  }) : _realtime = realtime ?? DatabaseRealtimeClient(core: core),
       _ownsRealtime = realtime == null {
    offline?.attachRemoteReader((collectionCode, documentId) async {
      try {
        return await getFromServer(
          collectionCode: collectionCode,
          documentId: documentId,
        );
      } on MebablException catch (error) {
        if (error.isNotFound) return null;
        rethrow;
      }
    });
  }

  /// Watches a document reference and emits an initial snapshot followed by
  /// refreshed snapshots after committed changes. Document data is always
  /// reloaded through the REST endpoint so the current `get` Security Rule is
  /// enforced, including after reconnects.
  Stream<DocumentSnapshot> watch({
    required String collectionCode,
    required String documentId,
    bool publicApplication = false,
    Duration debounce = const Duration(milliseconds: 60),
  }) {
    final remote = _realtime.watchDocument(
      collectionCode: collectionCode,
      documentId: documentId,
      publicApplication: publicApplication,
      debounce: debounce,
      read: () async {
        try {
          return await get(
            collectionCode: collectionCode,
            documentId: documentId,
            publicApplication: publicApplication,
          );
        } on MebablException catch (error) {
          if (error.isNotFound) return null;
          rethrow;
        }
      },
    );
    final cache = offline;
    if (cache == null || publicApplication) return remote;

    // Authenticate and perform the first authoritative read before exposing
    // any previously cached private document. Cached data is used only after a
    // transport failure, never as a fallback for 401/403/404 authorization.
    return Stream<DocumentSnapshot>.multi((controller) {
      StreamSubscription<OfflineDocumentChange>? localSubscription;
      StreamSubscription<DocumentSnapshot>? remoteSubscription;
      var cancelled = false;
      var streamClosed = false;
      var localInitialized = false;
      var localDone = false;
      var remoteDone = false;

      void closeWhenBothDone() {
        if (!streamClosed && localDone && remoteDone) {
          streamClosed = true;
          unawaited(controller.close());
        }
      }

      Future<void> closeForAuthorization() async {
        if (streamClosed) return;
        streamClosed = true;
        await localSubscription?.cancel();
        await remoteSubscription?.cancel();
        await controller.close();
      }

      controller.onCancel = () async {
        cancelled = true;
        await localSubscription?.cancel();
        await remoteSubscription?.cancel();
      };

      unawaited(() async {
        try {
          Document? initialDocument;
          var initialFromCache = false;
          try {
            initialDocument = await getFromServer(
              collectionCode: collectionCode,
              documentId: documentId,
            );
            final optimistic = await cache.getCachedDocument(
              collectionCode: collectionCode,
              documentId: documentId,
            );
            if (optimistic?.hasPendingWrites == true) {
              initialDocument = optimistic;
              initialFromCache = true;
            }
          } on MebablException catch (error) {
            if (error.isNetworkError || error.isTimeout) {
              initialDocument = await cache.getCachedDocument(
                collectionCode: collectionCode,
                documentId: documentId,
              );
              initialFromCache = true;
              if (initialDocument == null) {
                // No cached value is not the same as a confirmed missing
                // document. Wait for the listener's next successful read.
              }
            } else if (error.isNotFound) {
              final optimistic = await cache.getCachedDocument(
                collectionCode: collectionCode,
                documentId: documentId,
              );
              initialDocument = optimistic?.hasPendingWrites == true
                  ? optimistic
                  : null;
              initialFromCache = optimistic?.hasPendingWrites == true;
              if (optimistic?.hasPendingWrites != true) {
                await cache.removeCachedDocument(collectionCode, documentId);
              }
            } else {
              rethrow;
            }
          }

          if (cancelled) return;
          if (initialDocument != null || !initialFromCache) {
            controller.add(
              DocumentSnapshot(
                document: initialDocument,
                isInitial: true,
                isFromCache: initialFromCache,
                hasPendingWrites: initialDocument?.hasPendingWrites ?? false,
              ),
            );
          }

          localSubscription = cache
              .watchCachedDocumentChanges(
                collectionCode: collectionCode,
                documentId: documentId,
              )
              .listen(
                (change) {
                  if (cancelled || streamClosed) return;
                  if (!localInitialized) {
                    localInitialized = true;
                    if (!change.hasPendingWrites) return;
                    // A pending optimistic write may have been queued between the
                    // preflight GET and listener attachment; do not drop that update.
                  }
                  controller.add(
                    DocumentSnapshot(
                      document: change.document,
                      isInitial: false,
                      isFromCache: change.isFromCache,
                      hasPendingWrites: change.hasPendingWrites,
                    ),
                  );
                },
                onError: controller.addError,
                onDone: () {
                  localDone = true;
                  closeWhenBothDone();
                },
              );

          remoteSubscription = remote.listen(
            (snapshot) {
              if (cancelled || streamClosed) return;
              controller.add(
                DocumentSnapshot(
                  document: snapshot.document,
                  isInitial: false,
                  eventId: snapshot.eventId,
                  isFromCache: snapshot.document?.isFromCache ?? false,
                  hasPendingWrites:
                      snapshot.document?.hasPendingWrites ?? false,
                ),
              );
            },
            onError: (Object error, StackTrace stackTrace) {
              if (cancelled || streamClosed) return;
              controller.addError(error, stackTrace);
              if (error is MebablException &&
                  (error.isUnauthorized || error.isForbidden)) {
                unawaited(closeForAuthorization());
              }
            },
            onDone: () {
              remoteDone = true;
              closeWhenBothDone();
            },
          );
        } on MebablException catch (error, stackTrace) {
          if (!cancelled) {
            controller.addError(error, stackTrace);
            await closeForAuthorization();
          }
        } catch (error, stackTrace) {
          if (!cancelled) {
            controller.addError(error, stackTrace);
            await closeForAuthorization();
          }
        }
      }());
    });
  }

  /// Releases a private realtime client created by this service. A
  /// MebablDatabaseService-managed shared client is disposed by its owner.
  Future<void> dispose() async {
    if (_ownsRealtime) await _realtime.dispose();
  }

  String _collectionPath(String collectionCode) {
    final code = CollectionsService.normalizeCollectionCode(collectionCode);
    return '/api/sdk/data/collections/by-code/${Uri.encodeComponent(code)}';
  }

  /// Creates a document with a caller-selected key.
  Future<Document> create({
    required String collectionCode,
    required String key,
    required Map<String, dynamic> data,
  }) async {
    final code = CollectionsService.normalizeCollectionCode(collectionCode);
    final path = _collectionPath(code);
    final normalizedKey = _normalizeKey(key);
    _validateData(data);

    try {
      final response = await core.http.post(
        '$path/documents',
        data: <String, dynamic>{'key': normalizedKey, 'data': data},
        authMode: MebablAuthMode.user,
      );
      final document = Document.fromJson(
        _readObject(response.data, 'create document'),
      );
      await _cacheBestEffort(code, document);
      return document;
    } on MebablException catch (error) {
      if (offline != null && (error.isNetworkError || error.isTimeout)) {
        return offline!.queueCreate(
          collectionCode: code,
          key: normalizedKey,
          data: data,
        );
      }
      rethrow;
    }
  }

  /// Gets a document by its backend document ID within a collection code.
  /// Set [publicApplication] to use the limited Public Application JWT; the
  /// backend still evaluates the published `get` rule before returning data.
  Future<Document> get({
    required String collectionCode,
    required String documentId,
    bool publicApplication = false,
  }) async {
    final code = CollectionsService.normalizeCollectionCode(collectionCode);
    try {
      final document = await getFromServer(
        collectionCode: code,
        documentId: documentId,
        publicApplication: publicApplication,
      );
      return document;
    } on MebablException catch (error) {
      if (offline != null &&
          !publicApplication &&
          (error.isNetworkError || error.isTimeout)) {
        final cached = await offline!.getCachedDocument(
          collectionCode: code,
          documentId: documentId,
        );
        if (cached != null) return cached;
      }
      rethrow;
    }
  }

  /// Performs an authoritative HTTP read without using the local cache.
  /// Transaction reads and conflict resolution must use this method.
  Future<Document> getFromServer({
    required String collectionCode,
    required String documentId,
    bool publicApplication = false,
  }) async {
    final path = _collectionPath(collectionCode);
    final document = _normalizeId(documentId, 'documentId');
    final response = await core.http.get(
      '$path/documents/${Uri.encodeComponent(document)}',
      authMode: publicApplication
          ? MebablAuthMode.application
          : MebablAuthMode.user,
    );
    final result = Document.fromJson(
      _readObject(response.data, 'get document'),
    );
    if (!publicApplication) {
      await _cacheBestEffort(
        CollectionsService.normalizeCollectionCode(collectionCode),
        result,
      );
    }
    return result;
  }

  /// Lists all documents allowed by the published `list` rule.
  ///
  /// This legacy endpoint is unbounded. Prefer [QueryService.execute] with
  /// cursor pagination for production collections.
  /// Set [publicApplication] to use the limited Public Application JWT.
  @Deprecated(
    'Unbounded collection read. Use database.query.execute for paginated reads.',
  )
  Future<List<Document>> list({
    required String collectionCode,
    bool publicApplication = false,
  }) async {
    final code = CollectionsService.normalizeCollectionCode(collectionCode);
    final path = _collectionPath(code);
    try {
      final response = await core.http.get(
        '$path/documents',
        authMode: publicApplication
            ? MebablAuthMode.application
            : MebablAuthMode.user,
      );
      final raw = response.data;
      if (raw is! List) {
        throw const FormatException('Documents response must be a JSON array.');
      }
      final documents = raw
          .map(
            (item) =>
                Document.fromJson(_readObject(item, 'document list item')),
          )
          .toList(growable: false);
      if (!publicApplication && offline != null) {
        try {
          await offline!.cacheServerDocuments(code, documents);
        } catch (_) {
          // Cache persistence is best-effort; the server response is valid.
        }
      }
      return List<Document>.unmodifiable(documents);
    } on MebablException catch (error) {
      if (offline != null &&
          !publicApplication &&
          (error.isNetworkError || error.isTimeout)) {
        return offline!.getCachedDocuments(collectionCode: code);
      }
      rethrow;
    }
  }

  /// Replaces a document only when [expectedVersion] matches its current
  /// version. A successful update increments the server version.
  ///
  /// This compatibility method preserves the original `Future<void>` API.
  /// Use [updateAndGetVersion] when the caller needs the new version without
  /// performing another read.
  Future<void> update({
    required String collectionCode,
    required String documentId,
    required String key,
    required Map<String, dynamic> data,
    required int expectedVersion,
  }) async {
    await updateAndGetVersion(
      collectionCode: collectionCode,
      documentId: documentId,
      key: key,
      data: data,
      expectedVersion: expectedVersion,
    );
  }

  /// Replaces a document only when [expectedVersion] matches its current
  /// version and returns the next version from the backend's strong ETag.
  /// This avoids an extra document read after a successful update.
  Future<int> updateAndGetVersion({
    required String collectionCode,
    required String documentId,
    required String key,
    required Map<String, dynamic> data,
    required int expectedVersion,
  }) async {
    final code = CollectionsService.normalizeCollectionCode(collectionCode);
    final path = _collectionPath(code);
    final document = _normalizeId(documentId, 'documentId');
    final normalizedKey = _normalizeKey(key);
    _validateData(data);
    _validateExpectedVersion(expectedVersion);

    try {
      final response = await core.http.put(
        '$path/documents/${Uri.encodeComponent(document)}',
        data: <String, dynamic>{'key': normalizedKey, 'data': data},
        headers: <String, dynamic>{'If-Match': '"$expectedVersion"'},
        authMode: MebablAuthMode.user,
      );
      final updatedVersion = DatabaseContractValidation.parseStrongEtagVersion(
        response.headers.value('etag'),
      );
      if (updatedVersion != expectedVersion + 1) {
        throw FormatException(
          'The backend returned document version $updatedVersion; expected ${expectedVersion + 1}.',
        );
      }
      await _refreshCacheBestEffort(code, document);
      return updatedVersion;
    } on MebablException catch (error) {
      if (offline != null && (error.isNetworkError || error.isTimeout)) {
        return offline!.queueReplace(
          collectionCode: code,
          documentId: document,
          key: normalizedKey,
          data: data,
          expectedVersion: expectedVersion,
        );
      }
      rethrow;
    }
  }

  /// Applies a partial nested-field update without replacing the full document.
  /// Set/delete operations and transforms are committed atomically, and the
  /// caller's [expectedVersion] is checked by the backend before any write.
  /// Returns the new document version.
  Future<int> updateFields({
    required String collectionCode,
    required String documentId,
    required int expectedVersion,
    Map<String, dynamic> setFields = const <String, dynamic>{},
    List<String> deleteFields = const <String>[],
    List<DocumentFieldTransform> transforms = const <DocumentFieldTransform>[],
  }) async {
    final code = CollectionsService.normalizeCollectionCode(collectionCode);
    final id = _normalizeId(documentId, 'documentId');
    try {
      final result = await DatabaseTransactionsService(core: core)
          .commit(<DatabaseWriteOperation>[
            DatabaseWriteOperation.update(
              collectionCode: code,
              documentId: id,
              expectedVersion: expectedVersion,
              setFields: setFields,
              deleteFields: deleteFields,
              transforms: transforms,
            ),
          ]);
      await _refreshCacheBestEffort(code, id);
      return result.results.single.version;
    } on MebablException catch (error) {
      if (offline != null && (error.isNetworkError || error.isTimeout)) {
        return offline!.queueFieldUpdate(
          collectionCode: code,
          documentId: id,
          expectedVersion: expectedVersion,
          setFields: setFields,
          deleteFields: deleteFields,
          transforms: transforms,
        );
      }
      rethrow;
    }
  }

  /// Soft-deletes a document only when [expectedVersion] still matches.
  Future<void> delete({
    required String collectionCode,
    required String documentId,
    required int expectedVersion,
  }) async {
    final code = CollectionsService.normalizeCollectionCode(collectionCode);
    final path = _collectionPath(code);
    final document = _normalizeId(documentId, 'documentId');
    _validateExpectedVersion(expectedVersion);
    try {
      await core.http.delete(
        '$path/documents/${Uri.encodeComponent(document)}',
        headers: <String, dynamic>{'If-Match': '"$expectedVersion"'},
        authMode: MebablAuthMode.user,
      );
      if (offline != null) await offline!.removeCachedDocument(code, document);
    } on MebablException catch (error) {
      if (offline != null && (error.isNetworkError || error.isTimeout)) {
        await offline!.queueDelete(
          collectionCode: code,
          documentId: document,
          expectedVersion: expectedVersion,
        );
        return;
      }
      rethrow;
    }
  }

  Future<void> _cacheBestEffort(
    String collectionCode,
    Document document,
  ) async {
    final engine = offline;
    if (engine == null) return;
    try {
      await engine.cacheServerDocument(collectionCode, document);
    } catch (_) {
      // A local cache failure must not turn a successful server write/read
      // into an API failure. The server remains the source of truth.
    }
  }

  Future<void> _refreshCacheBestEffort(
    String collectionCode,
    String documentId,
  ) async {
    final engine = offline;
    if (engine == null) return;
    try {
      final document = await getFromServer(
        collectionCode: collectionCode,
        documentId: documentId,
      );
      await engine.cacheServerDocument(collectionCode, document);
    } catch (_) {
      // The write already succeeded on the server. A failed cache refresh
      // must not make the successful write appear to have failed.
    }
  }

  /// Executes the legacy same-collection batch contract atomically.
  ///
  /// This endpoint remains for compatibility and its update operation
  /// replaces the full document. Prefer [MebablDatabaseService.transactions]
  /// for multi-collection atomic writes, partial field updates, and transforms.
  @Deprecated('Use database.transactions.commit() for new atomic write sets.')
  Future<BatchWriteDocumentsResponse> batchWrite({
    required String collectionCode,
    required List<BatchWriteDocumentOperation> operations,
  }) async {
    final path = _collectionPath(collectionCode);
    _validateBatch(operations);

    final response = await core.http.post(
      '$path/documents/batch',
      data: <String, dynamic>{
        'operations': operations
            .map((operation) => operation.toJson())
            .toList(growable: false),
      },
      authMode: MebablAuthMode.user,
    );

    final result = BatchWriteDocumentsResponse.fromJson(
      _readObject(response.data, 'batch write documents'),
    );
    if (CollectionsService.normalizeCollectionCode(result.collectionCode) !=
        CollectionsService.normalizeCollectionCode(collectionCode)) {
      throw const FormatException(
        'Batch write response collectionCode does not match the requested collection.',
      );
    }
    if (result.results.length != operations.length) {
      throw FormatException(
        'Batch write returned ${result.results.length} results for ${operations.length} operations.',
      );
    }
    for (var index = 0; index < operations.length; index++) {
      if (result.results[index].type != operations[index].type) {
        throw FormatException(
          'Batch write result type at index $index does not match the submitted operation.',
        );
      }
    }
    return result;
  }

  static void _validateBatch(List<BatchWriteDocumentOperation> operations) {
    if (operations.isEmpty || operations.length > maximumBatchOperations) {
      throw ArgumentError.value(
        operations.length,
        'operations.length',
        'Must contain between 1 and $maximumBatchOperations operations.',
      );
    }

    final documentIds = <String>{};
    final desiredKeys = <String>{};
    var payloadBytes = 0;

    for (final operation in operations) {
      final json = operation.toJson();

      final documentId = json['documentId'];
      if (documentId is String && !documentIds.add(documentId)) {
        throw ArgumentError(
          'Document $documentId is targeted more than once in the batch.',
        );
      }

      final key = json['key'];
      if (key is String && !desiredKeys.add(key)) {
        throw ArgumentError('The batch contains duplicate target key "$key".');
      }

      final data = json['data'];
      if (data is Map<String, dynamic>) {
        payloadBytes += utf8.encode(jsonEncode(data)).length;
        if (payloadBytes > maximumBatchPayloadBytes) {
          throw ArgumentError(
            'Aggregate batch data cannot exceed $maximumBatchPayloadBytes UTF-8 bytes.',
          );
        }
      }
    }
  }

  static String _normalizeId(String value, String parameterName) {
    final id = value.trim();
    return DatabaseContractValidation.normalizeGuid(id, parameterName);
  }

  static String _normalizeKey(String value) {
    final key = value.trim();
    if (key.isEmpty) {
      throw ArgumentError.value(value, 'key', 'Cannot be empty.');
    }
    if (key.length > _maximumKeyLength ||
        DatabaseContractValidation.containsControlCharacters(key)) {
      throw ArgumentError.value(
        value,
        'key',
        'Must not exceed $_maximumKeyLength characters or contain control characters.',
      );
    }
    return key;
  }

  static void _validateData(Map<String, dynamic> data) {
    try {
      final encoded = jsonEncode(data);
      final decoded = jsonDecode(encoded);
      if (decoded is! Map<String, dynamic>) {
        throw const FormatException('Document data must be a JSON object.');
      }
    } on JsonUnsupportedObjectError catch (error) {
      throw FormatException('Document data is not JSON serializable: $error');
    } on FormatException {
      rethrow;
    }
  }

  static void _validateExpectedVersion(int value) {
    if (value < 1 || value >= 0x7fffffff) {
      throw ArgumentError.value(
        value,
        'expectedVersion',
        'Must be a positive 32-bit integer below the maximum version.',
      );
    }
  }

  static Map<String, dynamic> _readObject(Object? value, String context) {
    if (value is! Map) {
      throw FormatException('$context response must be a JSON object.');
    }

    try {
      return Map<String, dynamic>.from(value);
    } on TypeError {
      throw FormatException(
        '$context response must use string property names.',
      );
    }
  }
}
