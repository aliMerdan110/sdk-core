import 'database_transaction_operation_result.dart';

class DatabaseTransactionResponse {
  final List<DatabaseTransactionOperationResult> results;

  DatabaseTransactionResponse({
    required List<DatabaseTransactionOperationResult> results,
  }) : results = List<DatabaseTransactionOperationResult>.unmodifiable(results);

  factory DatabaseTransactionResponse.fromJson(Map<String, dynamic> json) {
    final rawResults = json['results'];
    if (rawResults is! List) {
      throw const FormatException(
        'Transaction response results must be a non-empty array.',
      );
    }

    final results = rawResults
        .map((item) {
          if (item is! Map) {
            throw const FormatException(
              'Transaction result must be an object.',
            );
          }
          try {
            return DatabaseTransactionOperationResult.fromJson(
              Map<String, dynamic>.from(item),
            );
          } on TypeError {
            throw const FormatException(
              'Transaction result keys must be strings.',
            );
          }
        })
        .toList(growable: false);

    for (var index = 0; index < results.length; index++) {
      if (results[index].index != index) {
        throw const FormatException(
          'Transaction results must preserve operation order.',
        );
      }
    }
    return DatabaseTransactionResponse(results: results);
  }
}
