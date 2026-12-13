import 'dart:convert';

import 'package:mebabl_core/mebabl_core.dart';

import '../collections/collections_service.dart';
import '../documents/documents_service.dart';
import 'database_transaction_context.dart';
import 'database_transaction_read_dependency.dart';
import 'database_transaction_response.dart';
import 'database_write_operation.dart';

/// Commits Project-scoped atomic write sets and runs optimistic interactive
/// transactions with bounded retry on server version conflicts.
class DatabaseTransactionsService {
  static const int maximumOperations = 500;
  static const int maximumPayloadBytes = 1024 * 1024;

  final MebablCore core;
  final DocumentsService? documents;

  DatabaseTransactionsService({required this.core, this.documents});

  Future<DatabaseTransactionResponse> commit(
    List<DatabaseWriteOperation> operations, {
    List<DatabaseTransactionReadDependency> reads =
        const <DatabaseTransactionReadDependency>[],
  }) async {
    _validateOperations(operations, reads);
    final response = await core.http.post(
      '/api/sdk/data/transactions',
      data: <String, dynamic>{
        'operations': operations
            .map((operation) => operation.toJson())
            .toList(growable: false),
        'reads': reads.map((read) => read.toJson()).toList(growable: false),
      },
      authMode: MebablAuthMode.user,
    );

    final raw = response.data;
    if (raw is! Map) {
      throw const FormatException('Transaction response must be an object.');
    }
    final parsed = DatabaseTransactionResponse.fromJson(
      Map<String, dynamic>.from(raw),
    );
    if (parsed.results.length != operations.length) {
      throw FormatException(
        'Transaction returned ${parsed.results.length} results for ${operations.length} operations.',
      );
    }

    for (var index = 0; index < operations.length; index++) {
      final operation = operations[index];
      final result = parsed.results[index];
      if (result.index != index ||
          result.collectionCode !=
              CollectionsService.normalizeCollectionCode(
                operation.collectionCode,
              ) ||
          result.type != operation.type) {
        throw FormatException(
          'Transaction result at index $index does not match the submitted operation.',
        );
      }
      if (operation.documentId != null &&
          result.documentId != operation.documentId!.toLowerCase()) {
        throw FormatException(
          'Transaction returned an unexpected document ID at index $index.',
        );
      }
      if (operation.expectedVersion != null &&
          result.version != operation.expectedVersion! + 1) {
        throw FormatException(
          'Transaction returned an unexpected document version at index $index.',
        );
      }
      if (operation.type == DatabaseWriteOperationType.create &&
          result.version != 1) {
        throw FormatException(
          'A newly created document must start at version 1 (operation $index).',
        );
      }
      if (result.isDeleted !=
          (operation.type == DatabaseWriteOperationType.delete)) {
        throw FormatException(
          'Transaction returned an invalid deleted state at index $index.',
        );
      }
    }

    return parsed;
  }

  /// Runs an interactive transaction. The callback may execute more than once
  /// when any read version changes before commit; do not perform external side
  /// effects inside the callback.
  Future<T> runTransaction<T>(
    Future<T> Function(DatabaseTransactionContext transaction) callback, {
    int maxAttempts = 5,
  }) async {
    if (maxAttempts < 1 || maxAttempts > 10) {
      throw ArgumentError.value(
        maxAttempts,
        'maxAttempts',
        'Must be between 1 and 10.',
      );
    }
    final documentService = documents;
    if (documentService == null) {
      throw StateError(
        'runTransaction requires a DatabaseTransactionsService created by MebablDatabaseService.',
      );
    }

    for (var attempt = 1; attempt <= maxAttempts; attempt++) {
      final transaction = DatabaseTransactionContext(
        documents: documentService,
      );
      final value = await callback(transaction);
      try {
        final operations = transaction.operations;
        final reads = transaction.readDependencies;
        if (operations.isNotEmpty || reads.isNotEmpty) {
          await commit(operations, reads: reads);
        }
        return value;
      } on DatabaseTransactionReadConflictException {
        if (attempt == maxAttempts) rethrow;
      } on MebablException catch (error) {
        if (!error.isConflict || attempt == maxAttempts) rethrow;
      }
    }
    throw StateError('Transaction retry loop terminated unexpectedly.');
  }

  static void _validateOperations(
    List<DatabaseWriteOperation> operations,
    List<DatabaseTransactionReadDependency> reads,
  ) {
    final total = operations.length + reads.length;
    if (total < 1 || total > maximumOperations) {
      throw ArgumentError.value(
        total,
        'transactionOperationCount',
        'Must contain between 1 and $maximumOperations combined reads and writes.',
      );
    }

    final documentIds = <String>{};
    final createKeys = <String>{};
    final encodedOperations = <Map<String, dynamic>>[];
    for (final operation in operations) {
      final json = operation.toJson();
      final id = json['documentId'];
      if (id is String && !documentIds.add(id)) {
        throw ArgumentError(
          'A document can be targeted only once in a transaction.',
        );
      }
      final key = json['key'];
      if (key is String) {
        final compositeKey = '${json['collectionCode']}\n$key';
        if (!createKeys.add(compositeKey)) {
          throw ArgumentError(
            'A transaction cannot create the same key twice in one collection.',
          );
        }
      }
      encodedOperations.add(json);
    }

    final readKeys = <String>{};
    for (final read in reads) {
      final key = '${read.collectionCode}::${read.documentId}';
      if (!readKeys.add(key)) {
        throw ArgumentError(
          'A document can be read only once in a transaction.',
        );
      }
    }

    final payloadBytes = utf8
        .encode(
          jsonEncode(<String, dynamic>{
            'operations': encodedOperations,
            'reads': reads.map((read) => read.toJson()).toList(growable: false),
          }),
        )
        .length;
    if (payloadBytes > maximumPayloadBytes) {
      throw ArgumentError(
        'Aggregate transaction payload cannot exceed $maximumPayloadBytes UTF-8 bytes.',
      );
    }
  }
}
