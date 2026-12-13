import '../common/database_contract_validation.dart';

/// A document returned by a Mebabl database query.
///
/// [version] is the optimistic-concurrency version. Pass it to document
/// update/delete operations to prevent overwriting a newer document.
class QueryResult {
  final String id;
  final String key;
  final Map<String, dynamic> data;
  final int version;
  final DateTime createdAt;
  final DateTime? updatedAt;
  final bool isFromCache;
  final bool hasPendingWrites;

  const QueryResult({
    required this.id,
    required this.key,
    required this.data,
    required this.version,
    required this.createdAt,
    required this.updatedAt,
    this.isFromCache = false,
    this.hasPendingWrites = false,
  });

  factory QueryResult.fromJson(Map<String, dynamic> json) {
    final rawData = json['data'];
    if (rawData is! Map) {
      throw const FormatException('Query result data must be a JSON object.');
    }

    final id = json['id'];
    final key = json['key'];
    final rawVersion = json['version'];
    final rawCreatedAt = json['createdAt'];
    final rawUpdatedAt = json['updatedAt'];

    if (id is! String || !DatabaseContractValidation.isGuid(id)) {
      throw const FormatException('Query result id must be a GUID.');
    }
    if (key is! String) {
      throw const FormatException('Query result key must be a string.');
    }
    if (rawVersion is! int || rawVersion < 1) {
      throw const FormatException(
        'Query result version must be a positive integer.',
      );
    }
    if (rawCreatedAt is! String) {
      throw const FormatException(
        'Query result createdAt must be an ISO-8601 string.',
      );
    }
    if (rawUpdatedAt != null && rawUpdatedAt is! String) {
      throw const FormatException(
        'Query result updatedAt must be a string or null.',
      );
    }

    final Map<String, dynamic> documentData;
    try {
      documentData = Map<String, dynamic>.from(rawData);
    } on TypeError {
      throw const FormatException(
        'Query result data must contain string property names.',
      );
    }

    if (json['isFromCache'] != null && json['isFromCache'] is! bool) {
      throw const FormatException(
        'Query result isFromCache must be a boolean.',
      );
    }
    if (json['hasPendingWrites'] != null && json['hasPendingWrites'] is! bool) {
      throw const FormatException(
        'Query result hasPendingWrites must be a boolean.',
      );
    }

    return QueryResult(
      id: id.toLowerCase(),
      key: key,
      data: Map<String, dynamic>.unmodifiable(documentData),
      version: rawVersion,
      createdAt: _parseDateTime(rawCreatedAt, 'createdAt'),
      updatedAt: rawUpdatedAt == null
          ? null
          : _parseDateTime(rawUpdatedAt as String, 'updatedAt'),
      isFromCache: json['isFromCache'] == true,
      hasPendingWrites: json['hasPendingWrites'] == true,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'key': key,
    'data': data,
    'version': version,
    'createdAt': createdAt.toIso8601String(),
    'updatedAt': updatedAt?.toIso8601String(),
    'isFromCache': isFromCache,
    'hasPendingWrites': hasPendingWrites,
  };

  static DateTime _parseDateTime(String value, String field) {
    final parsed = DateTime.tryParse(value);
    if (parsed == null) {
      throw FormatException('Query result $field is not a valid date.');
    }
    return parsed;
  }
}
