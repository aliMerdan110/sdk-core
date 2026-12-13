import 'dart:convert';

import '../common/database_contract_validation.dart';

enum DocumentFieldTransformType { increment, arrayUnion, serverTimestamp }

/// A server-side mutation applied atomically with the document write.
///
/// Use [increment], [arrayUnion], or [serverTimestamp]. Transforms are not
/// encoded as magic values inside document JSON, so ordinary application data
/// cannot accidentally be interpreted as an operation.
class DocumentFieldTransform {
  final String fieldPath;
  final DocumentFieldTransformType type;
  final num? operand;
  final List<Object?>? values;

  const DocumentFieldTransform._({
    required this.fieldPath,
    required this.type,
    this.operand,
    this.values,
  });

  factory DocumentFieldTransform.increment(String fieldPath, num amount) {
    if (amount is double && !amount.isFinite) {
      throw ArgumentError.value(amount, 'amount', 'Must be finite.');
    }
    if (amount is! int && amount is! double) {
      throw ArgumentError.value(
        amount,
        'amount',
        'Must be an integer or finite double.',
      );
    }
    return DocumentFieldTransform._(
      fieldPath: _normalizePath(fieldPath),
      type: DocumentFieldTransformType.increment,
      operand: amount,
    );
  }

  factory DocumentFieldTransform.arrayUnion(
    String fieldPath,
    List<Object?> values,
  ) {
    final normalized = List<Object?>.unmodifiable(_normalizeJsonList(values));
    return DocumentFieldTransform._(
      fieldPath: _normalizePath(fieldPath),
      type: DocumentFieldTransformType.arrayUnion,
      values: normalized,
    );
  }

  factory DocumentFieldTransform.serverTimestamp(String fieldPath) {
    return DocumentFieldTransform._(
      fieldPath: _normalizePath(fieldPath),
      type: DocumentFieldTransformType.serverTimestamp,
    );
  }

  factory DocumentFieldTransform.fromJson(Map<String, dynamic> json) {
    final path = json['fieldPath'];
    final rawType = json['type'];
    if (path is! String || rawType is! String) {
      throw const FormatException('Document field transform is invalid.');
    }
    switch (rawType) {
      case 'increment':
        final operand = json['operand'];
        if (operand is! num) {
          throw const FormatException('Increment operand must be numeric.');
        }
        return DocumentFieldTransform.increment(path, operand);
      case 'arrayUnion':
        final values = json['values'];
        if (values is! List) {
          throw const FormatException('ArrayUnion values must be an array.');
        }
        return DocumentFieldTransform.arrayUnion(
          path,
          List<Object?>.from(values),
        );
      case 'serverTimestamp':
        return DocumentFieldTransform.serverTimestamp(path);
      default:
        throw FormatException(
          'Unsupported document field transform type "$rawType".',
        );
    }
  }

  Map<String, dynamic> toJson() {
    final result = <String, dynamic>{
      'fieldPath': _normalizePath(fieldPath),
      'type': switch (type) {
        DocumentFieldTransformType.increment => 'increment',
        DocumentFieldTransformType.arrayUnion => 'arrayUnion',
        DocumentFieldTransformType.serverTimestamp => 'serverTimestamp',
      },
    };

    switch (type) {
      case DocumentFieldTransformType.increment:
        result['operand'] = operand;
        break;
      case DocumentFieldTransformType.arrayUnion:
        result['values'] = values;
        break;
      case DocumentFieldTransformType.serverTimestamp:
        break;
    }
    return result;
  }

  static String _normalizePath(String value) =>
      DatabaseContractValidation.normalizeQueryFieldPath(value);

  static List<Object?> _normalizeJsonList(List<Object?> values) {
    try {
      final decoded = jsonDecode(jsonEncode(values));
      if (decoded is! List) {
        throw const FormatException('ArrayUnion values must be a JSON array.');
      }
      return List<Object?>.from(decoded);
    } on JsonUnsupportedObjectError catch (error) {
      throw FormatException(
        'ArrayUnion values must be JSON serializable: $error',
      );
    }
  }
}
