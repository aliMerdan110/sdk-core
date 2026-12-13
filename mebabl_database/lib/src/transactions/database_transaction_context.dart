import 'dart:math';

import 'package:mebabl_core/mebabl_core.dart';

import '../documents/document.dart';
import '../documents/documents_service.dart';
import 'database_transaction_read_dependency.dart';
import 'database_write_operation.dart';
import '../documents/document_field_transform.dart';

/// Interactive transaction context. Reads are collected as version
/// preconditions and validated atomically by the server at commit time.
/// Reads must be completed before the first write, matching Firestore's
/// transaction ordering model.
class DatabaseTransactionContext {
  final DocumentsService _documents;
  final Map<String, DatabaseTransactionReadDependency> _reads = {};
  final Map<String, Document?> _readDocuments = {};
  final List<DatabaseWriteOperation> _operations = [];
  final Set<String> _writeTargets = {};
  bool _hasWritten = false;

  DatabaseTransactionContext({required DocumentsService documents})
    : _documents = documents;

  Future<Document?> get({
    required String collectionCode,
    required String documentId,
  }) async {
    if (_hasWritten) {
      throw StateError(
        'All transaction reads must complete before any write is queued.',
      );
    }

    final normalizedCode = collectionCode.trim().toLowerCase();
    final normalizedId = documentId.trim().toLowerCase();
    final key = '$normalizedCode::$normalizedId';
    if (_readDocuments.containsKey(key)) return _readDocuments[key];
    try {
      final document = await _documents.getFromServer(
        collectionCode: normalizedCode,
        documentId: normalizedId,
      );
      _recordRead(
        DatabaseTransactionReadDependency(
          collectionCode: normalizedCode,
          documentId: normalizedId,
          expectedVersion: document.version,
        ),
      );
      _readDocuments[key] = document;
      return document;
    } on MebablException catch (error) {
      if (!error.isNotFound) rethrow;
      _recordRead(
        DatabaseTransactionReadDependency(
          collectionCode: normalizedCode,
          documentId: normalizedId,
          expectedVersion: null,
        ),
      );
      _readDocuments[key] = null;
      return null;
    }
  }

  void create({
    required String collectionCode,
    required String key,
    required Map<String, dynamic> data,
    String? documentId,
    List<DocumentFieldTransform> transforms = const <DocumentFieldTransform>[],
  }) {
    _hasWritten = true;
    final id = documentId ?? _newGuid();
    _ensureWriteTarget(collectionCode, id);
    _operations.add(
      DatabaseWriteOperation.create(
        collectionCode: collectionCode,
        key: key,
        documentId: id,
        data: data,
        transforms: transforms,
      ),
    );
  }

  void update({
    required String collectionCode,
    required Document document,
    Map<String, dynamic> setFields = const <String, dynamic>{},
    List<String> deleteFields = const <String>[],
    List<DocumentFieldTransform> transforms = const <DocumentFieldTransform>[],
  }) {
    _requireRead(collectionCode, document);
    _hasWritten = true;
    _ensureWriteTarget(collectionCode, document.id);
    _operations.add(
      DatabaseWriteOperation.update(
        collectionCode: collectionCode,
        documentId: document.id,
        expectedVersion: document.version,
        setFields: setFields,
        deleteFields: deleteFields,
        transforms: transforms,
      ),
    );
  }

  void delete({required String collectionCode, required Document document}) {
    _requireRead(collectionCode, document);
    _hasWritten = true;
    _ensureWriteTarget(collectionCode, document.id);
    _operations.add(
      DatabaseWriteOperation.delete(
        collectionCode: collectionCode,
        documentId: document.id,
        expectedVersion: document.version,
      ),
    );
  }

  List<DatabaseTransactionReadDependency> get readDependencies =>
      List<DatabaseTransactionReadDependency>.unmodifiable(_reads.values);

  List<DatabaseWriteOperation> get operations =>
      List<DatabaseWriteOperation>.unmodifiable(_operations);

  void _recordRead(DatabaseTransactionReadDependency dependency) {
    final key = '${dependency.collectionCode}::${dependency.documentId}';
    final previous = _reads[key];
    if (previous != null &&
        previous.expectedVersion != dependency.expectedVersion) {
      throw const DatabaseTransactionReadConflictException(
        'A document changed between repeated reads in the same transaction.',
      );
    }
    _reads[key] = dependency;
  }

  void _requireRead(String collectionCode, Document document) {
    final code = collectionCode.trim().toLowerCase();
    final key = '$code::${document.id.toLowerCase()}';
    final read = _reads[key];
    if (read == null || read.expectedVersion != document.version) {
      throw StateError(
        'A transaction can update or delete only a document read by the same transaction.',
      );
    }
  }

  void _ensureWriteTarget(String collectionCode, String documentId) {
    final key =
        '${collectionCode.trim().toLowerCase()}::${documentId.toLowerCase()}';
    if (!_writeTargets.add(key)) {
      throw ArgumentError(
        'A document may be written only once in one transaction.',
      );
    }
  }

  static String _newGuid() {
    final bytes = List<int>.generate(16, (_) => Random.secure().nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    final hex = bytes
        .map((value) => value.toRadixString(16).padLeft(2, '0'))
        .join();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
  }
}

class DatabaseTransactionReadConflictException implements Exception {
  final String message;
  const DatabaseTransactionReadConflictException(this.message);
  @override
  String toString() => message;
}
