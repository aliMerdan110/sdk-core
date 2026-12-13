import '../documents/document.dart';
import '../transactions/database_write_operation.dart';

enum OfflinePendingWriteStatus { pending, conflict, blocked }

enum OfflineConflictResolution { acceptServer, keepLocal }

class OfflinePendingWrite {
  final int id;
  final DatabaseWriteOperation operation;
  final OfflinePendingWriteStatus status;
  final String? error;
  final DateTime createdAt;

  const OfflinePendingWrite({
    required this.id,
    required this.operation,
    required this.status,
    required this.error,
    required this.createdAt,
  });
}

class OfflineSyncResult {
  final int processed;
  final int remaining;
  final OfflinePendingWrite? conflict;
  final String? blockedReason;

  const OfflineSyncResult({
    required this.processed,
    required this.remaining,
    this.conflict,
    this.blockedReason,
  });

  bool get hasConflict => conflict != null;
  bool get isBlocked => blockedReason != null;
}

class OfflineDocumentChange {
  final String collectionCode;
  final String documentId;
  final Document? document;
  final bool isFromCache;
  final bool hasPendingWrites;

  const OfflineDocumentChange({
    required this.collectionCode,
    required this.documentId,
    required this.document,
    this.isFromCache = true,
    this.hasPendingWrites = false,
  });
}
