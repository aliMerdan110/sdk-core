import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:mebabl_core/mebabl_core.dart';
import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';
import 'package:sembast/sembast.dart';
import 'package:sembast/sembast_io.dart' as sembast_io;
import 'package:sembast_web/sembast_web.dart' as sembast_web;

import '../collections/collections_service.dart';
import '../documents/document.dart';
import '../documents/document_field_transform.dart';
import '../query/query_page.dart';
import '../transactions/database_transactions_service.dart';
import '../transactions/database_transaction_response.dart';
import '../transactions/database_write_operation.dart';
import 'database_offline_models.dart';
import 'database_offline_options.dart';

/// Persistent, Project + Account-scoped local cache and ordered write queue.
///
/// The local database is an optimization and a pending-write journal, never an
/// authorization boundary. Every queued write is re-authorized by the server
/// when synchronized. Supply an encrypted [DatabaseOfflineOptions.codec] when
/// the application caches sensitive data.
class DatabaseOfflineEngine with WidgetsBindingObserver {
  static const String _documentsStoreName = 'cached_documents';
  static const String _queriesStoreName = 'cached_queries';
  static const String _pendingStoreName = 'pending_writes';

  final MebablCore core;
  final DatabaseOfflineOptions options;
  final Database _database;
  final _documentsStore = stringMapStoreFactory.store(_documentsStoreName);
  final _queriesStore = stringMapStoreFactory.store(_queriesStoreName);
  final _pendingStore = intMapStoreFactory.store(_pendingStoreName);
  final _changes = StreamController<OfflineDocumentChange>.broadcast();
  final _pendingChanges =
      StreamController<List<OfflinePendingWrite>>.broadcast();
  StreamSubscription<List<ConnectivityResult>>? _connectivitySubscription;
  Future<Document?> Function(String collectionCode, String documentId)?
  _remoteReader;
  bool _syncing = false;
  bool _closed = false;
  bool _remoteReaderAttached = false;

  DatabaseOfflineEngine._({
    required this.core,
    required this.options,
    required Database database,
  }) : _database = database;

  static Future<DatabaseOfflineEngine> open({
    required MebablCore core,
    required DatabaseOfflineOptions options,
  }) async {
    options.validate();
    WidgetsFlutterBinding.ensureInitialized();
    final account = _scopePart(options.accountScope.trim());
    // Cache ownership follows Project + Account, not one Application. This
    // allows two client Applications in the same Project to share a logical
    // offline data scope when the host app intentionally supplies the same
    // accountScope.
    final requestedName = options.databaseName ?? 'database.db';
    // Always namespace the physical database by the Project + Account scope,
    // even when the caller supplies a friendly filename. This prevents two
    // accounts from accidentally opening the same local database.
    final name = 'babilo_${account}_$requestedName';

    final Database database;
    if (kIsWeb) {
      database = await sembast_web.databaseFactoryWeb.openDatabase(
        name,
        codec: options.codec,
      );
    } else {
      final directory = await getApplicationSupportDirectory();
      await directory.create(recursive: true);
      final filePath = path.join(directory.path, name);
      database = await sembast_io.databaseFactoryIo.openDatabase(
        filePath,
        codec: options.codec,
      );
    }

    final engine = DatabaseOfflineEngine._(
      core: core,
      options: options,
      database: database,
    );
    WidgetsBinding.instance.addObserver(engine);
    if (options.autoSync) {
      engine._connectivitySubscription = Connectivity().onConnectivityChanged
          .listen((results) {
            if (engine._remoteReaderAttached &&
                results.any((result) => result != ConnectivityResult.none)) {
              unawaited(
                engine
                    .syncPendingWrites()
                    .then<void>((_) {})
                    .catchError((Object _) {}),
              );
            }
          });
    }
    return engine;
  }

  Stream<OfflineDocumentChange> get documentChanges => _changes.stream;
  Stream<List<OfflinePendingWrite>> get pendingChanges =>
      _pendingChanges.stream;

  void attachRemoteReader(
    Future<Document?> Function(String collectionCode, String documentId) reader,
  ) {
    _remoteReader = reader;
    _remoteReaderAttached = true;
    if (options.autoSync) {
      unawaited(_syncWhenConnected());
    }
  }

  Future<void> _syncWhenConnected() async {
    try {
      final connectivity = await Connectivity().checkConnectivity();
      if (connectivity.any((result) => result != ConnectivityResult.none)) {
        await syncPendingWrites();
      }
    } catch (_) {
      // Connectivity detection is advisory. API requests remain authoritative.
    }
  }

  Future<Document?> getCachedDocument({
    required String collectionCode,
    required String documentId,
  }) async {
    _ensureOpen();
    final code = _normalizeCollection(collectionCode);
    final id = documentId.trim().toLowerCase();
    final raw = await _documentsStore
        .record(_documentKey(code, id))
        .get(_database);
    if (raw == null || raw['_deleted'] == true) return null;
    final document = Document.fromJson(Map<String, dynamic>.from(raw));
    return document.copyWith(
      isFromCache: true,
      hasPendingWrites: await _hasPending(code, id),
    );
  }

  Future<List<Document>> getCachedDocuments({
    required String collectionCode,
  }) async {
    _ensureOpen();
    final code = _normalizeCollection(collectionCode);
    final records = await _documentsStore.find(_database);
    final result = <Document>[];
    for (final record in records) {
      final value = record.value;
      if (value['collectionCode'] != code || value['_deleted'] == true) {
        continue;
      }
      final document = Document.fromJson(Map<String, dynamic>.from(value));
      result.add(
        document.copyWith(
          isFromCache: true,
          hasPendingWrites: await _hasPending(code, document.id),
        ),
      );
    }
    result.sort((left, right) => left.createdAt.compareTo(right.createdAt));
    return List<Document>.unmodifiable(result);
  }

  Stream<OfflineDocumentChange> watchCachedDocumentChanges({
    required String collectionCode,
    required String documentId,
  }) {
    final code = _normalizeCollection(collectionCode);
    final id = documentId.trim().toLowerCase();
    return Stream<OfflineDocumentChange>.multi((controller) {
      var initialized = false;
      var cancelled = false;
      final buffered = <OfflineDocumentChange>[];
      final subscription = _changes.stream
          .where(
            (change) =>
                change.collectionCode == code && change.documentId == id,
          )
          .listen((change) {
            if (cancelled) return;
            if (!initialized) {
              buffered.add(change);
            } else {
              controller.add(change);
            }
          }, onError: controller.addError);

      controller.onCancel = () async {
        cancelled = true;
        await subscription.cancel();
      };

      unawaited(() async {
        try {
          final raw = await _documentsStore
              .record(_documentKey(code, id))
              .get(_database);
          final pending = await _hasPending(code, id);
          final document = raw == null || raw['_deleted'] == true
              ? null
              : Document.fromJson(
                  Map<String, dynamic>.from(raw),
                ).copyWith(isFromCache: true, hasPendingWrites: pending);
          if (cancelled) return;
          controller.add(
            OfflineDocumentChange(
              collectionCode: code,
              documentId: id,
              document: document,
              isFromCache: true,
              hasPendingWrites: pending,
            ),
          );
          initialized = true;
          for (final change in buffered) {
            if (cancelled) break;
            controller.add(change);
          }
          buffered.clear();
        } catch (error, stackTrace) {
          if (!cancelled) controller.addError(error, stackTrace);
        }
      }());
    });
  }

  Stream<Document?> watchCachedDocument({
    required String collectionCode,
    required String documentId,
  }) => watchCachedDocumentChanges(
    collectionCode: collectionCode,
    documentId: documentId,
  ).map((change) => change.document);

  Future<void> cacheServerDocument(String collectionCode, Document document) =>
      cacheServerDocuments(collectionCode, <Document>[
        document,
      ], invalidateQueries: true);

  Future<void> cacheServerDocuments(
    String collectionCode,
    Iterable<Document> documents, {
    bool replacePendingWrites = false,
    bool invalidateQueries = false,
  }) async {
    _ensureOpen();
    final code = _normalizeCollection(collectionCode);
    final normalized = documents
        .map(
          (document) =>
              document.copyWith(isFromCache: false, hasPendingWrites: false),
        )
        .toList(growable: false);
    if (normalized.isEmpty) return;
    final accepted = <Document>[];
    await _database.transaction((transaction) async {
      // Never let a background GET or query response overwrite an optimistic
      // local mutation that is still waiting in the durable write journal.
      final pendingRecords = await _pendingStore.find(transaction);
      final pendingKeys = <String>{};
      for (final record in pendingRecords) {
        final rawOperation = record.value['operation'];
        if (rawOperation is! Map) continue;
        try {
          final operation = DatabaseWriteOperation.fromJson(
            Map<String, dynamic>.from(rawOperation),
          );
          final id = operation.documentId;
          if (id != null) {
            pendingKeys.add(_documentKey(operation.collectionCode, id));
          }
        } catch (_) {
          // A malformed queue item is retained for explicit recovery; it must
          // not cause unrelated cache writes to fail.
        }
      }

      for (final document in normalized) {
        final key = _documentKey(code, document.id);
        if (!replacePendingWrites && pendingKeys.contains(key)) continue;
        await _documentsStore.record(key).put(transaction, <String, Object?>{
          ...document.toJson(),
          'collectionCode': code,
          '_deleted': false,
        });
        accepted.add(document);
      }
      if (invalidateQueries) {
        await _invalidateQueries(code, client: transaction);
      }
    });
    for (final document in accepted) {
      _emitDocument(code, document.id, document);
    }
  }

  /// Removes a server-confirmed deletion from the local document cache and
  /// invalidates cached query pages in the same local transaction.
  Future<void> removeCachedDocument(
    String collectionCode,
    String documentId,
  ) async {
    _ensureOpen();
    final code = _normalizeCollection(collectionCode);
    final id = documentId.trim().toLowerCase();
    await _database.transaction((transaction) async {
      await _documentsStore.record(_documentKey(code, id)).delete(transaction);
      await _invalidateQueries(code, client: transaction);
    });
    _emitDocument(code, id, null);
  }

  Future<void> invalidateCachedQueries(String collectionCode) async {
    _ensureOpen();
    final code = _normalizeCollection(collectionCode);
    await _database.transaction((transaction) async {
      await _invalidateQueries(code, client: transaction);
    });
  }

  Future<void> cacheQuery(
    String collectionCode,
    String key,
    QueryPage page,
  ) async {
    _ensureOpen();
    final code = _normalizeCollection(collectionCode);
    await _queriesStore.record(key).put(_database, <String, Object?>{
      'collectionCode': code,
      'page': page.toJson(),
      'cachedAt': DateTime.now().toUtc().toIso8601String(),
    });
  }

  Future<QueryPage?> getCachedQuery(String collectionCode, String key) async {
    _ensureOpen();
    final code = _normalizeCollection(collectionCode);
    final record = await _queriesStore.record(key).get(_database);
    if (record == null || record['collectionCode'] != code) return null;
    final page = record['page'];
    if (page is! Map) return null;
    return QueryPage.fromJson(Map<String, dynamic>.from(page)).asFromCache();
  }

  Future<Document> queueCreate({
    required String collectionCode,
    required String key,
    required Map<String, dynamic> data,
    String? documentId,
  }) async {
    _ensureOpen();
    final code = _normalizeCollection(collectionCode);
    final id = documentId ?? _newGuid();
    final now = DateTime.now().toUtc();
    final normalizedData = _jsonMap(data);
    final document = Document(
      id: id,
      key: key.trim(),
      data: normalizedData,
      version: 1,
      createdAt: now,
      updatedAt: null,
      isFromCache: true,
      hasPendingWrites: true,
    );
    final operation = DatabaseWriteOperation.create(
      collectionCode: code,
      key: key,
      documentId: id,
      data: normalizedData,
    );
    await _database.transaction((transaction) async {
      final existing = await _documentsStore
          .record(_documentKey(code, id))
          .get(transaction);
      if (existing != null) {
        throw StateError(
          'The local document ID $id is already present in this cache.',
        );
      }
      await _documentsStore.record(_documentKey(code, id)).put(
        transaction,
        <String, Object?>{
          ...document.toJson(),
          'collectionCode': code,
          '_deleted': false,
        },
      );
      await _enqueue(transaction, operation);
      await _invalidateQueries(code, client: transaction);
    });
    _emitDocument(code, id, document);
    await _emitPending();
    return document;
  }

  Future<int> queueReplace({
    required String collectionCode,
    required String documentId,
    required String key,
    required Map<String, dynamic> data,
    required int expectedVersion,
  }) async {
    _ensureOpen();
    final code = _normalizeCollection(collectionCode);
    final id = documentId.trim().toLowerCase();
    if (data.keys.any((field) => field.contains('.'))) {
      throw ArgumentError(
        'Offline full-document replacement does not support root keys containing dots.',
      );
    }
    final nextData = _jsonMap(data);
    Document? next;
    await _database.transaction((transaction) async {
      final raw = await _documentsStore
          .record(_documentKey(code, id))
          .get(transaction);
      if (raw == null || raw['_deleted'] == true) {
        throw StateError(
          'Cannot queue an offline replacement without a cached document. Read it while online first.',
        );
      }
      final cached = Document.fromJson(Map<String, dynamic>.from(raw));
      if (cached.version != expectedVersion) {
        throw StateError(
          'The supplied version does not match the latest local document version.',
        );
      }
      if (key.trim() != cached.key) {
        throw UnsupportedError(
          'Offline document replacement cannot change the document key.',
        );
      }
      final deletes = cached.data.keys
          .where((field) => !nextData.containsKey(field))
          .toList(growable: false);
      final operation = DatabaseWriteOperation.update(
        collectionCode: code,
        documentId: id,
        expectedVersion: cached.version,
        setFields: nextData,
        deleteFields: deletes,
      );
      next = cached.copyWith(
        data: nextData,
        version: cached.version + 1,
        updatedAt: DateTime.now().toUtc(),
        isFromCache: true,
        hasPendingWrites: true,
      );
      await _documentsStore.record(_documentKey(code, id)).put(
        transaction,
        <String, Object?>{
          ...next!.toJson(),
          'collectionCode': code,
          '_deleted': false,
        },
      );
      await _enqueue(transaction, operation);
      await _invalidateQueries(code, client: transaction);
    });
    final committed = next!;
    _emitDocument(code, id, committed);
    await _emitPending();
    return committed.version;
  }

  Future<int> queueFieldUpdate({
    required String collectionCode,
    required String documentId,
    required int expectedVersion,
    Map<String, dynamic> setFields = const <String, dynamic>{},
    List<String> deleteFields = const <String>[],
    List<DocumentFieldTransform> transforms = const <DocumentFieldTransform>[],
  }) async {
    _ensureOpen();
    final code = _normalizeCollection(collectionCode);
    final id = documentId.trim().toLowerCase();
    Document? next;
    await _database.transaction((transaction) async {
      final raw = await _documentsStore
          .record(_documentKey(code, id))
          .get(transaction);
      if (raw == null || raw['_deleted'] == true) {
        throw StateError(
          'Cannot queue an offline update without a cached document. Read it while online first.',
        );
      }
      final cached = Document.fromJson(Map<String, dynamic>.from(raw));
      if (cached.version != expectedVersion) {
        throw StateError(
          'The supplied version does not match the latest local document version.',
        );
      }
      final operation = DatabaseWriteOperation.update(
        collectionCode: code,
        documentId: id,
        expectedVersion: cached.version,
        setFields: setFields,
        deleteFields: deleteFields,
        transforms: transforms,
      );
      final nextData = _applyLocalMutations(
        cached.data,
        setFields,
        deleteFields,
        transforms,
      );
      next = cached.copyWith(
        data: nextData,
        version: cached.version + 1,
        updatedAt: DateTime.now().toUtc(),
        isFromCache: true,
        hasPendingWrites: true,
      );
      await _documentsStore.record(_documentKey(code, id)).put(
        transaction,
        <String, Object?>{
          ...next!.toJson(),
          'collectionCode': code,
          '_deleted': false,
        },
      );
      await _enqueue(transaction, operation);
      await _invalidateQueries(code, client: transaction);
    });
    final committed = next!;
    _emitDocument(code, id, committed);
    await _emitPending();
    return committed.version;
  }

  Future<void> queueDelete({
    required String collectionCode,
    required String documentId,
    required int expectedVersion,
  }) async {
    _ensureOpen();
    final code = _normalizeCollection(collectionCode);
    final id = documentId.trim().toLowerCase();
    await _database.transaction((transaction) async {
      final raw = await _documentsStore
          .record(_documentKey(code, id))
          .get(transaction);
      if (raw == null || raw['_deleted'] == true) {
        throw StateError(
          'Cannot queue an offline delete without a cached document.',
        );
      }
      final cached = Document.fromJson(Map<String, dynamic>.from(raw));
      if (cached.version != expectedVersion) {
        throw StateError(
          'The supplied version does not match the latest local document version.',
        );
      }
      final pending = await _pendingForDocumentAt(transaction, code, id);
      final unsyncedCreate = pending.any(
        (item) => item.operation.type == DatabaseWriteOperationType.create,
      );
      if (unsyncedCreate) {
        for (final item in pending) {
          await _pendingStore.record(item.id).delete(transaction);
        }
      } else {
        await _enqueue(
          transaction,
          DatabaseWriteOperation.delete(
            collectionCode: code,
            documentId: id,
            expectedVersion: cached.version,
          ),
        );
      }
      await _documentsStore
          .record(_documentKey(code, id))
          .put(transaction, <String, Object?>{
            ...cached.toJson(),
            'collectionCode': code,
            '_deleted': true,
            'hasPendingWrites': !unsyncedCreate,
            'isFromCache': true,
          });
      await _invalidateQueries(code, client: transaction);
    });
    _emitDocument(
      code,
      id,
      null,
      isFromCache: true,
      hasPendingWrites: await _hasPending(code, id),
    );
    await _emitPending();
  }

  Future<List<OfflinePendingWrite>> pendingWrites() async {
    _ensureOpen();
    final records = await _orderedPending();
    return List<OfflinePendingWrite>.unmodifiable(records.map(_pendingModel));
  }

  /// Re-enables a write that was blocked by a non-transient server response.
  /// Use after correcting permissions, validation data, or session state.
  Future<void> retryBlockedWrite(int queueId) async {
    _ensureOpen();
    final value = await _pendingStore.record(queueId).get(_database);
    if (value == null) {
      throw StateError('Pending write $queueId no longer exists.');
    }
    final pending = _pendingModelFromValue(queueId, value);
    if (pending.status != OfflinePendingWriteStatus.blocked) {
      throw StateError('Pending write $queueId is not blocked.');
    }
    await _pendingStore.record(queueId).put(_database, <String, Object?>{
      ...value,
      'status': 'pending',
      'error': null,
    });
    await _emitPending();
  }

  Future<OfflineSyncResult> syncPendingWrites() async {
    _ensureOpen();
    if (_syncing) {
      final pending = await pendingWrites();
      return OfflineSyncResult(processed: 0, remaining: pending.length);
    }
    _syncing = true;
    var processed = 0;
    try {
      // Work from stable queue IDs, but reload each record immediately before
      // sending it. Earlier writes may have rebased later versions for the same
      // document after a successful server commit.
      final queueIds = (await _orderedPending())
          .map((record) => record.key)
          .toList(growable: false);
      for (final queueId in queueIds) {
        final value = await _pendingStore.record(queueId).get(_database);
        if (value == null) continue;
        final model = _pendingModelFromValue(queueId, value);
        if (model.status == OfflinePendingWriteStatus.conflict) {
          return OfflineSyncResult(
            processed: processed,
            remaining: (await pendingWrites()).length,
            conflict: model,
          );
        }
        if (model.status == OfflinePendingWriteStatus.blocked) {
          return OfflineSyncResult(
            processed: processed,
            remaining: (await pendingWrites()).length,
            blockedReason: model.error ?? 'A pending write is blocked.',
          );
        }
        DatabaseTransactionResponse commit;
        try {
          commit = await DatabaseTransactionsService(
            core: core,
          ).commit(<DatabaseWriteOperation>[model.operation]);
        } on MebablException catch (error) {
          if (error.isNetworkError || error.isTimeout) break;
          if (error.isConflict) {
            await _pendingStore.record(queueId).put(
              _database,
              <String, Object?>{
                ...value,
                'status': 'conflict',
                'error': error.message,
              },
            );
            await _emitPending();
            final refreshedValue = await _pendingStore
                .record(queueId)
                .get(_database);
            if (refreshedValue == null) {
              throw StateError(
                'The conflicted offline operation disappeared from the local queue.',
              );
            }
            final refreshed = _pendingModelFromValue(queueId, refreshedValue);
            return OfflineSyncResult(
              processed: processed,
              remaining: (await pendingWrites()).length,
              conflict: refreshed,
            );
          }
          await _pendingStore.record(queueId).put(_database, <String, Object?>{
            ...value,
            'status': 'blocked',
            'error': error.message,
          });
          await _emitPending();
          return OfflineSyncResult(
            processed: processed,
            remaining: (await pendingWrites()).length,
            blockedReason: error.message,
          );
        }

        // The server commit has succeeded. A later cache refresh/auth failure
        // must never put this operation back in the queue and apply it twice.
        final operation = model.operation;
        final committedVersion = commit.results.single.version;
        final id = operation.documentId;
        if (id != null) {
          await _acknowledgeCommittedWrite(
            queueId,
            operation,
            committedVersion,
          );
        } else {
          await _pendingStore.record(queueId).delete(_database);
        }
        processed++;
        try {
          if (id != null) {
            await _reconcileAfterSync(operation, committedVersion);
          }
        } catch (_) {
          // Commit is authoritative. Retain the local confirmed version and let
          // a later read refresh the cache; do not replay an already committed write.
        }
        await _emitPending();
      }
      final remaining = await pendingWrites();
      return OfflineSyncResult(
        processed: processed,
        remaining: remaining.length,
      );
    } finally {
      _syncing = false;
    }
  }

  Future<void> _acknowledgeCommittedWrite(
    int queueId,
    DatabaseWriteOperation committedOperation,
    int committedVersion,
  ) async {
    final documentId = committedOperation.documentId;
    if (documentId == null) {
      await _pendingStore.record(queueId).delete(_database);
      return;
    }
    final collectionCode = committedOperation.collectionCode;
    await _database.transaction((transaction) async {
      await _pendingStore.record(queueId).delete(transaction);
      final records = await _pendingStore.find(transaction);
      records.sort((left, right) => left.key.compareTo(right.key));
      var nextExpectedVersion = committedVersion;
      for (final record in records) {
        final rawOperation = record.value['operation'];
        if (rawOperation is! Map) continue;
        final old = DatabaseWriteOperation.fromJson(
          Map<String, dynamic>.from(rawOperation),
        );
        if (old.collectionCode != collectionCode ||
            old.documentId != documentId) {
          continue;
        }
        final currentStatus = record.value['status'];
        if (currentStatus == 'conflict') continue;

        final DatabaseWriteOperation rebased;
        switch (old.type) {
          case DatabaseWriteOperationType.update:
            rebased = DatabaseWriteOperation.update(
              collectionCode: old.collectionCode,
              documentId: old.documentId!,
              expectedVersion: nextExpectedVersion,
              setFields: old.setFields ?? const <String, dynamic>{},
              deleteFields: old.deleteFields ?? const <String>[],
              transforms: old.transforms ?? const <DocumentFieldTransform>[],
            );
            break;
          case DatabaseWriteOperationType.delete:
            rebased = DatabaseWriteOperation.delete(
              collectionCode: old.collectionCode,
              documentId: old.documentId!,
              expectedVersion: nextExpectedVersion,
            );
            break;
          case DatabaseWriteOperationType.create:
            throw StateError(
              'An offline create cannot follow a committed write for the same document.',
            );
        }
        nextExpectedVersion++;
        await _pendingStore.record(record.key).put(
          transaction,
          <String, Object?>{
            ...record.value,
            'operation': rebased.toJson(),
            // A blocked write remains blocked until an explicit retry, but its
            // expected version must track earlier writes that just committed.
            'status': currentStatus == 'blocked' ? 'blocked' : 'pending',
          },
        );
      }
    });
  }

  /// Resolves a queued write conflict explicitly. [keepLocal] rebases pending
  /// update/delete operations on the current server version; it never silently
  /// overwrites server data without an explicit caller decision.
  Future<void> resolveConflict(
    int queueId, {
    required OfflineConflictResolution resolution,
  }) async {
    _ensureOpen();
    final snapshotValue = await _pendingStore.record(queueId).get(_database);
    if (snapshotValue == null) {
      throw StateError('Pending write $queueId no longer exists.');
    }
    final conflicting = _pendingModelFromValue(queueId, snapshotValue);
    if (conflicting.status != OfflinePendingWriteStatus.conflict) {
      throw StateError('Pending write $queueId is not in conflict.');
    }
    final operation = conflicting.operation;
    final documentId = operation.documentId;
    if (documentId == null) {
      throw StateError('Conflicted operation has no document ID.');
    }
    final code = operation.collectionCode;
    final related = await _pendingForDocument(code, documentId);

    if (resolution == OfflineConflictResolution.acceptServer) {
      // Fetch first. If the server cannot be reached, keep the durable queue
      // and optimistic cache intact so the caller can retry later.
      final remote = await _remoteReader?.call(code, documentId);
      await _database.transaction((transaction) async {
        for (final item in related) {
          await _pendingStore.record(item.id).delete(transaction);
        }
        if (remote == null) {
          await _documentsStore
              .record(_documentKey(code, documentId))
              .delete(transaction);
        } else {
          await _documentsStore
              .record(_documentKey(code, documentId))
              .put(transaction, <String, Object?>{
                ...remote
                    .copyWith(isFromCache: false, hasPendingWrites: false)
                    .toJson(),
                'collectionCode': code,
                '_deleted': false,
              });
        }
        await _invalidateQueries(code, client: transaction);
      });
      await _emitPending();
      _emitDocument(
        code,
        documentId,
        remote,
        isFromCache: false,
        hasPendingWrites: false,
      );
      return;
    }

    if (operation.type == DatabaseWriteOperationType.create) {
      throw StateError(
        'A conflicted offline create needs a new document key and ID. Discard it or recreate it with a different key.',
      );
    }
    final remote = await _remoteReader?.call(code, documentId);
    if (remote == null) {
      throw StateError(
        'The server document no longer exists; use acceptServer or recreate it.',
      );
    }

    var nextVersion = remote.version;
    var local = remote;
    final rebasedOperations = <int, DatabaseWriteOperation>{};
    for (final item in related) {
      final old = item.operation;
      final DatabaseWriteOperation rebased;
      if (old.type == DatabaseWriteOperationType.update) {
        rebased = DatabaseWriteOperation.update(
          collectionCode: code,
          documentId: documentId,
          expectedVersion: nextVersion,
          setFields: old.setFields ?? const <String, dynamic>{},
          deleteFields: old.deleteFields ?? const <String>[],
          transforms: old.transforms ?? const <DocumentFieldTransform>[],
        );
        local = local.copyWith(
          data: _applyLocalMutations(
            local.data,
            rebased.setFields ?? const <String, dynamic>{},
            rebased.deleteFields ?? const <String>[],
            rebased.transforms ?? const <DocumentFieldTransform>[],
          ),
          version: nextVersion + 1,
          updatedAt: DateTime.now().toUtc(),
          isFromCache: true,
          hasPendingWrites: true,
        );
        nextVersion++;
      } else if (old.type == DatabaseWriteOperationType.delete) {
        rebased = DatabaseWriteOperation.delete(
          collectionCode: code,
          documentId: documentId,
          expectedVersion: nextVersion,
        );
        nextVersion++;
      } else {
        throw StateError(
          'A create cannot be rebased over an existing document.',
        );
      }
      rebasedOperations[item.id] = rebased;
    }

    final hasPendingDelete = related.any(
      (item) => item.operation.type == DatabaseWriteOperationType.delete,
    );
    await _database.transaction((transaction) async {
      for (final item in related) {
        final current = await _pendingStore.record(item.id).get(transaction);
        if (current == null) continue;
        await _pendingStore.record(item.id).put(transaction, <String, Object?>{
          ...current,
          'operation': rebasedOperations[item.id]!.toJson(),
          'status': 'pending',
          'error': null,
        });
      }
      await _documentsStore
          .record(_documentKey(code, documentId))
          .put(transaction, <String, Object?>{
            ...local.toJson(),
            'collectionCode': code,
            '_deleted': hasPendingDelete,
            'hasPendingWrites': true,
            'isFromCache': true,
          });
      await _invalidateQueries(code, client: transaction);
    });
    await _emitPending();
    _emitDocument(
      code,
      documentId,
      hasPendingDelete ? null : local,
      isFromCache: true,
      hasPendingWrites: true,
    );
  }

  Future<void> clearLocalData() async {
    _ensureOpen();
    await _database.transaction((transaction) async {
      await _documentsStore.delete(transaction);
      await _queriesStore.delete(transaction);
      await _pendingStore.delete(transaction);
    });
    await _emitPending();
  }

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    WidgetsBinding.instance.removeObserver(this);
    await _connectivitySubscription?.cancel();
    await _changes.close();
    await _pendingChanges.close();
    await _database.close();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed &&
        options.autoSync &&
        _remoteReaderAttached) {
      unawaited(
        syncPendingWrites().then<void>((_) {}).catchError((Object _) {}),
      );
    }
  }

  Future<void> _reconcileAfterSync(
    DatabaseWriteOperation operation,
    int serverVersion,
  ) async {
    final id = operation.documentId;
    if (id == null) return;
    final code = operation.collectionCode;
    final stillPending = await _hasPending(code, id);
    if (operation.type == DatabaseWriteOperationType.delete && !stillPending) {
      await _documentsStore.record(_documentKey(code, id)).delete(_database);
      _emitDocument(code, id, null);
      return;
    }
    if (stillPending) return;

    Document? remote;
    try {
      remote = await _remoteReader?.call(code, id);
    } catch (_) {
      // The write is already committed. A follow-up GET is only a cache
      // reconciliation step and must not cause the write to be replayed.
    }
    if (remote != null) {
      await cacheServerDocument(code, remote);
    } else {
      final current = await getCachedDocument(
        collectionCode: code,
        documentId: id,
      );
      if (current != null) {
        final confirmed = current.copyWith(
          version: serverVersion,
          isFromCache: true,
          hasPendingWrites: false,
        );
        await cacheServerDocument(code, confirmed);
      }
    }
  }

  Future<int> _enqueue(
    DatabaseClient client,
    DatabaseWriteOperation operation,
  ) async {
    final current = await _pendingStore.count(client);
    if (current >= options.maximumPendingWrites) {
      throw StateError(
        'The offline write queue reached its configured limit (${options.maximumPendingWrites}).',
      );
    }
    return _pendingStore.add(client, <String, Object?>{
      'operation': operation.toJson(),
      'status': 'pending',
      'error': null,
      'createdAt': DateTime.now().toUtc().toIso8601String(),
    });
  }

  Future<List<RecordSnapshot<int, Map<String, Object?>>>>
  _orderedPending() async {
    final records = await _pendingStore.find(_database);
    records.sort((left, right) => left.key.compareTo(right.key));
    return records;
  }

  OfflinePendingWrite _pendingModel(
    RecordSnapshot<int, Map<String, Object?>> snapshot,
  ) => _pendingModelFromValue(snapshot.key, snapshot.value);

  OfflinePendingWrite _pendingModelFromValue(
    int id,
    Map<String, Object?> value,
  ) {
    final rawOperation = value['operation'];
    if (rawOperation is! Map) {
      throw FormatException('Queued operation $id is invalid.');
    }
    final createdAtRaw = value['createdAt'];
    final statusRaw = value['status'];
    final status = switch (statusRaw) {
      'conflict' => OfflinePendingWriteStatus.conflict,
      'blocked' => OfflinePendingWriteStatus.blocked,
      _ => OfflinePendingWriteStatus.pending,
    };
    return OfflinePendingWrite(
      id: id,
      operation: DatabaseWriteOperation.fromJson(
        Map<String, dynamic>.from(rawOperation),
      ),
      status: status,
      error: value['error'] as String?,
      createdAt: createdAtRaw is String
          ? DateTime.parse(createdAtRaw)
          : DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
    );
  }

  Future<List<OfflinePendingWrite>> _pendingForDocument(
    String collectionCode,
    String documentId,
  ) async {
    final records = await _orderedPending();
    return records
        .map(_pendingModel)
        .where(
          (item) =>
              item.operation.collectionCode == collectionCode &&
              item.operation.documentId == documentId,
        )
        .toList(growable: false);
  }

  Future<List<OfflinePendingWrite>> _pendingForDocumentAt(
    DatabaseClient client,
    String collectionCode,
    String documentId,
  ) async {
    final records = await _pendingStore.find(client);
    records.sort((left, right) => left.key.compareTo(right.key));
    return records
        .map(_pendingModel)
        .where(
          (item) =>
              item.operation.collectionCode == collectionCode &&
              item.operation.documentId == documentId,
        )
        .toList(growable: false);
  }

  Future<bool> _hasPending(String collectionCode, String documentId) async =>
      (await _pendingForDocument(collectionCode, documentId)).isNotEmpty;

  Future<void> _emitPending() async {
    if (_pendingChanges.isClosed) return;
    _pendingChanges.add(await pendingWrites());
  }

  Future<void> _invalidateQueries(
    String collectionCode, {
    DatabaseClient? client,
  }) async {
    final databaseClient = client ?? _database;
    final records = await _queriesStore.find(databaseClient);
    for (final record in records.where(
      (record) => record.value['collectionCode'] == collectionCode,
    )) {
      await _queriesStore.record(record.key).delete(databaseClient);
    }
  }

  void _emitDocument(
    String collectionCode,
    String documentId,
    Document? document, {
    bool? isFromCache,
    bool? hasPendingWrites,
  }) {
    if (!_changes.isClosed) {
      _changes.add(
        OfflineDocumentChange(
          collectionCode: collectionCode,
          documentId: documentId,
          document: document,
          isFromCache: isFromCache ?? document?.isFromCache ?? false,
          hasPendingWrites:
              hasPendingWrites ?? document?.hasPendingWrites ?? false,
        ),
      );
    }
  }

  static Map<String, dynamic> _applyLocalMutations(
    Map<String, dynamic> source,
    Map<String, dynamic> setFields,
    List<String> deleteFields,
    List<DocumentFieldTransform> transforms,
  ) {
    final data = _jsonMap(source);
    for (final entry in setFields.entries) {
      _setPath(data, entry.key, entry.value);
    }
    for (final field in deleteFields) {
      _deletePath(data, field);
    }
    final now = DateTime.now().toUtc().toIso8601String();
    for (final transform in transforms) {
      final current = _getPath(data, transform.fieldPath);
      switch (transform.type) {
        case DocumentFieldTransformType.increment:
          final operand = transform.operand!;
          final value = current is num ? current + operand : operand;
          if (value is double && !value.isFinite) {
            throw StateError('Local Increment result is not finite.');
          }
          _setPath(data, transform.fieldPath, value);
          break;
        case DocumentFieldTransformType.arrayUnion:
          final values = current is List
              ? List<Object?>.from(current)
              : <Object?>[];
          for (final item in transform.values ?? const <Object?>[]) {
            if (!values.any((value) => _jsonEquivalent(value, item))) {
              values.add(item);
            }
          }
          _setPath(data, transform.fieldPath, values);
          break;
        case DocumentFieldTransformType.serverTimestamp:
          _setPath(data, transform.fieldPath, now);
          break;
      }
    }
    return data;
  }

  static Object? _getPath(Map<String, dynamic> data, String pathValue) {
    Object? current = data;
    for (final part in pathValue.split('.')) {
      if (current is! Map || !current.containsKey(part)) return null;
      current = current[part];
    }
    return current;
  }

  static void _setPath(
    Map<String, dynamic> data,
    String pathValue,
    Object? value,
  ) {
    final parts = pathValue.split('.');
    if (parts.isEmpty || parts.any((part) => part.trim().isEmpty)) {
      throw ArgumentError.value(
        pathValue,
        'pathValue',
        'Field path contains an empty segment.',
      );
    }
    Map<String, dynamic> current = data;
    for (final part in parts.take(parts.length - 1)) {
      final existing = current[part];
      if (existing == null) {
        final child = <String, dynamic>{};
        current[part] = child;
        current = child;
      } else if (existing is Map) {
        final child = Map<String, dynamic>.from(existing);
        current[part] = child;
        current = child;
      } else {
        throw StateError(
          'Cannot apply local nested mutation through a non-object field "$part".',
        );
      }
    }
    current[parts.last] = value;
  }

  static void _deletePath(Map<String, dynamic> data, String pathValue) {
    final parts = pathValue.split('.');
    if (parts.isEmpty || parts.any((part) => part.trim().isEmpty)) {
      throw ArgumentError.value(
        pathValue,
        'pathValue',
        'Field path contains an empty segment.',
      );
    }
    Map<String, dynamic> current = data;
    for (final part in parts.take(parts.length - 1)) {
      final next = current[part];
      if (next is! Map) return;
      final child = Map<String, dynamic>.from(next);
      current[part] = child;
      current = child;
    }
    current.remove(parts.last);
  }

  static bool _jsonEquivalent(Object? left, Object? right) {
    if (left is num && right is num) return left == right;
    if (left is Map && right is Map) {
      if (left.length != right.length) return false;
      final leftKeys = left.keys.map((key) => key.toString()).toSet();
      final rightKeys = right.keys.map((key) => key.toString()).toSet();
      if (!leftKeys.containsAll(rightKeys) ||
          !rightKeys.containsAll(leftKeys)) {
        return false;
      }
      for (final key in leftKeys) {
        if (!_jsonEquivalent(left[key], right[key])) return false;
      }
      return true;
    }
    if (left is List && right is List) {
      if (left.length != right.length) return false;
      for (var index = 0; index < left.length; index++) {
        if (!_jsonEquivalent(left[index], right[index])) return false;
      }
      return true;
    }
    return left == right;
  }

  static Map<String, dynamic> _jsonMap(Map<String, dynamic> input) {
    final decoded = jsonDecode(jsonEncode(input));
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException(
        'Offline document data must be a JSON object.',
      );
    }
    return Map<String, dynamic>.from(decoded);
  }

  static String _documentKey(String collectionCode, String documentId) =>
      '$collectionCode::$documentId';
  static String _normalizeCollection(String value) =>
      CollectionsService.normalizeCollectionCode(value);
  static String _scopePart(String value) =>
      base64Url.encode(utf8.encode(value)).replaceAll('=', '');

  static String _newGuid() {
    final bytes = List<int>.generate(16, (_) => Random.secure().nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    final hex = bytes
        .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
        .join();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
  }

  void _ensureOpen() {
    if (_closed) throw StateError('Database offline engine is closed.');
  }
}
