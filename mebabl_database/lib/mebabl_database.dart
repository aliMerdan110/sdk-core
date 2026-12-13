import 'package:mebabl_core/mebabl_core.dart';

import 'src/collections/collections_service.dart';
import 'src/documents/documents_service.dart';
import 'src/query/query_service.dart';
import 'src/realtime/database_realtime_client.dart';
import 'src/transactions/database_transactions_service.dart';
import 'src/offline/database_offline_engine.dart';
import 'src/offline/database_offline_options.dart';
import 'src/offline/database_offline_models.dart';

export 'src/collections/collection.dart';
export 'src/collections/collections_service.dart';

export 'src/documents/document.dart';
export 'src/documents/documents_service.dart';
export 'src/documents/batch_write_document_operation.dart';
export 'src/documents/batch_write_document_result.dart';
export 'src/documents/batch_write_documents_response.dart';
export 'src/documents/document_field_transform.dart';

export 'src/query/query_filter.dart';
export 'src/query/local_query_evaluator.dart';
export 'src/query/query_operator.dart';
export 'src/query/query_request.dart';
export 'src/query/query_result.dart';
export 'src/query/query_page.dart';
export 'src/query/query_service.dart';
export 'src/query/query_sort.dart';

export 'src/realtime/database_realtime_event.dart';
export 'src/realtime/document_snapshot.dart';
export 'src/realtime/query_snapshot.dart';

export 'src/transactions/database_write_operation.dart';
export 'src/transactions/database_transaction_operation_result.dart';
export 'src/transactions/database_transaction_response.dart';
export 'src/transactions/database_transactions_service.dart';
export 'src/transactions/database_transaction_context.dart';
export 'src/transactions/database_transaction_read_dependency.dart';
export 'src/offline/database_offline_engine.dart';
export 'src/offline/database_offline_models.dart';
export 'src/offline/database_offline_options.dart';

/// Entry point for Mebabl's project-scoped database service.
class MebablDatabaseService {
  final MebablCore core;
  final DatabaseOfflineEngine? offline;

  late final CollectionsService collections;
  late final DocumentsService documents;
  late final QueryService query;
  late final DatabaseTransactionsService transactions;
  late final DatabaseRealtimeClient _realtime;

  MebablDatabaseService({required this.core}) : offline = null {
    _initialize();
  }

  MebablDatabaseService._({required this.core, required this.offline}) {
    _initialize();
  }

  /// Creates a Database service with persistent Account-scoped offline cache
  /// and a durable pending-write queue. Call [dispose] when signing out or
  /// permanently disposing this Account's Database session.
  static Future<MebablDatabaseService> createWithOfflinePersistence({
    required MebablCore core,
    required DatabaseOfflineOptions options,
  }) async {
    final engine = await DatabaseOfflineEngine.open(
      core: core,
      options: options,
    );
    return MebablDatabaseService._(core: core, offline: engine);
  }

  void _initialize() {
    _realtime = DatabaseRealtimeClient(core: core);
    collections = CollectionsService(core: core);
    documents = DocumentsService(
      core: core,
      realtime: _realtime,
      offline: offline,
    );
    query = QueryService(core: core, realtime: _realtime, offline: offline);
    transactions = DatabaseTransactionsService(
      core: core,
      documents: documents,
    );
  }

  /// Number of locally queued writes awaiting synchronization.
  Future<List<OfflinePendingWrite>> pendingWrites() async {
    final engine = offline;
    if (engine == null) return const <OfflinePendingWrite>[];
    return engine.pendingWrites();
  }

  /// Manually triggers synchronization. Automatic synchronization is enabled
  /// by default when offline persistence is configured.
  Future<OfflineSyncResult> syncPendingWrites() async {
    final engine = offline;
    if (engine == null) {
      throw StateError(
        'Offline persistence is not enabled for this Database service.',
      );
    }
    return engine.syncPendingWrites();
  }

  /// Removes locally persisted documents, cached queries, and queued writes.
  /// Call when the signed-in Account's local data should be erased.
  Stream<OfflineDocumentChange> get offlineDocumentChanges =>
      offline?.documentChanges ?? const Stream<OfflineDocumentChange>.empty();

  Stream<List<OfflinePendingWrite>> get offlinePendingChanges =>
      offline?.pendingChanges ??
      const Stream<List<OfflinePendingWrite>>.empty();

  Future<void> retryBlockedWrite(int queueId) async {
    final engine = offline;
    if (engine == null) throw StateError('Offline persistence is not enabled.');
    await engine.retryBlockedWrite(queueId);
    await engine.syncPendingWrites();
  }

  Future<void> resolveWriteConflict(
    int queueId, {
    required OfflineConflictResolution resolution,
  }) async {
    final engine = offline;
    if (engine == null) throw StateError('Offline persistence is not enabled.');
    await engine.resolveConflict(queueId, resolution: resolution);
    if (resolution == OfflineConflictResolution.keepLocal) {
      await engine.syncPendingWrites();
    }
  }

  Future<void> clearOfflineData() async {
    final engine = offline;
    if (engine == null) return;
    await engine.clearLocalData();
  }

  Future<void> dispose() async {
    await _realtime.dispose();
    await offline?.close();
  }
}
