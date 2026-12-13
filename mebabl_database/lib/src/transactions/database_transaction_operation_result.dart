import '../common/database_contract_validation.dart';
import 'database_write_operation.dart';

class DatabaseTransactionOperationResult {
  final int index;
  final String collectionCode;
  final DatabaseWriteOperationType type;
  final String documentId;
  final int version;
  final bool isDeleted;

  const DatabaseTransactionOperationResult({
    required this.index,
    required this.collectionCode,
    required this.type,
    required this.documentId,
    required this.version,
    required this.isDeleted,
  });

  factory DatabaseTransactionOperationResult.fromJson(
    Map<String, dynamic> json,
  ) {
    final index = json['index'];
    final collectionCode = json['collectionCode'];
    final rawType = json['type'];
    final documentId = json['documentId'];
    final version = json['version'];
    final isDeleted = json['isDeleted'];

    if (index is! int ||
        index < 0 ||
        collectionCode is! String ||
        collectionCode.trim().isEmpty ||
        documentId is! String ||
        !DatabaseContractValidation.isGuid(documentId) ||
        version is! int ||
        version < 1 ||
        isDeleted is! bool) {
      throw const FormatException(
        'Transaction operation result has invalid fields.',
      );
    }

    final type = _parseType(rawType);
    if (isDeleted != (type == DatabaseWriteOperationType.delete)) {
      throw const FormatException(
        'Transaction result isDeleted does not match its operation type.',
      );
    }

    return DatabaseTransactionOperationResult(
      index: index,
      collectionCode: collectionCode.trim().toLowerCase(),
      type: type,
      documentId: documentId.toLowerCase(),
      version: version,
      isDeleted: isDeleted,
    );
  }

  static DatabaseWriteOperationType _parseType(Object? value) {
    if (value is String) {
      switch (value.toLowerCase()) {
        case 'create':
          return DatabaseWriteOperationType.create;
        case 'update':
          return DatabaseWriteOperationType.update;
        case 'delete':
          return DatabaseWriteOperationType.delete;
      }
    }
    if (value is int) {
      switch (value) {
        case 1:
          return DatabaseWriteOperationType.create;
        case 2:
          return DatabaseWriteOperationType.update;
        case 3:
          return DatabaseWriteOperationType.delete;
      }
    }
    throw const FormatException(
      'Transaction result operation type is unsupported.',
    );
  }
}
