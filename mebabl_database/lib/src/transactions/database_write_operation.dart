import 'dart:convert';

import '../collections/collections_service.dart';
import '../common/database_contract_validation.dart';
import '../documents/document_field_transform.dart';

enum DatabaseWriteOperationType { create, update, delete }

/// One write in an atomic Project transaction. A transaction may write to
/// multiple collections, but every update/delete must include the version
/// read by the caller so the backend can reject stale commits.
class DatabaseWriteOperation {
  final String collectionCode;
  final DatabaseWriteOperationType type;
  final String? key;
  final Map<String, dynamic>? data;
  final String? documentId;
  final int? expectedVersion;
  final Map<String, dynamic>? setFields;
  final List<String>? deleteFields;
  final List<DocumentFieldTransform>? transforms;

  const DatabaseWriteOperation._({
    required this.collectionCode,
    required this.type,
    this.key,
    this.data,
    this.documentId,
    this.expectedVersion,
    this.setFields,
    this.deleteFields,
    this.transforms,
  });

  factory DatabaseWriteOperation.create({
    required String collectionCode,
    required String key,
    required Map<String, dynamic> data,
    String? documentId,
    List<DocumentFieldTransform> transforms = const <DocumentFieldTransform>[],
  }) {
    _validateTransforms(transforms);
    return DatabaseWriteOperation._(
      collectionCode: _normalizeCollectionCode(collectionCode),
      type: DatabaseWriteOperationType.create,
      key: _normalizeKey(key),
      documentId: documentId == null ? null : _normalizeId(documentId),
      data: _normalizeMap(data, 'data'),
      transforms: List<DocumentFieldTransform>.unmodifiable(transforms),
    );
  }

  factory DatabaseWriteOperation.update({
    required String collectionCode,
    required String documentId,
    required int expectedVersion,
    Map<String, dynamic> setFields = const <String, dynamic>{},
    List<String> deleteFields = const <String>[],
    List<DocumentFieldTransform> transforms = const <DocumentFieldTransform>[],
  }) {
    final operation = DatabaseWriteOperation._(
      collectionCode: _normalizeCollectionCode(collectionCode),
      type: DatabaseWriteOperationType.update,
      documentId: _normalizeId(documentId),
      expectedVersion: _normalizeVersion(expectedVersion),
      setFields: _normalizeMap(setFields, 'setFields'),
      deleteFields: List<String>.unmodifiable(
        deleteFields.map(DatabaseContractValidation.normalizeQueryFieldPath),
      ),
      transforms: List<DocumentFieldTransform>.unmodifiable(transforms),
    );
    operation._validateFieldMutations();
    return operation;
  }

  factory DatabaseWriteOperation.delete({
    required String collectionCode,
    required String documentId,
    required int expectedVersion,
  }) {
    return DatabaseWriteOperation._(
      collectionCode: _normalizeCollectionCode(collectionCode),
      type: DatabaseWriteOperationType.delete,
      documentId: _normalizeId(documentId),
      expectedVersion: _normalizeVersion(expectedVersion),
    );
  }

  factory DatabaseWriteOperation.fromJson(Map<String, dynamic> json) {
    final collectionCode = json['collectionCode'];
    final rawType = json['type'];
    if (collectionCode is! String || rawType is! String) {
      throw const FormatException(
        'Database write operation is missing collectionCode or type.',
      );
    }
    final transformsRaw = json['transforms'];
    final transforms = transformsRaw == null
        ? const <DocumentFieldTransform>[]
        : (transformsRaw as List)
              .map((item) {
                if (item is! Map) {
                  throw const FormatException('Transform must be an object.');
                }
                return DocumentFieldTransform.fromJson(
                  Map<String, dynamic>.from(item),
                );
              })
              .toList(growable: false);

    switch (rawType) {
      case 'create':
        final key = json['key'];
        final data = json['data'];
        if (key is! String || data is! Map) {
          throw const FormatException('Create operation is invalid.');
        }
        return DatabaseWriteOperation.create(
          collectionCode: collectionCode,
          key: key,
          documentId: json['documentId'] as String?,
          data: Map<String, dynamic>.from(data),
          transforms: transforms,
        );
      case 'update':
        final id = json['documentId'];
        final version = json['expectedVersion'];
        final setFieldsRaw = json['setFields'];
        final deleteFieldsRaw = json['deleteFields'];
        if (id is! String ||
            version is! int ||
            (setFieldsRaw != null && setFieldsRaw is! Map) ||
            (deleteFieldsRaw != null && deleteFieldsRaw is! List)) {
          throw const FormatException('Update operation is invalid.');
        }
        return DatabaseWriteOperation.update(
          collectionCode: collectionCode,
          documentId: id,
          expectedVersion: version,
          setFields: setFieldsRaw == null
              ? const <String, dynamic>{}
              : Map<String, dynamic>.from(setFieldsRaw as Map),
          deleteFields: deleteFieldsRaw == null
              ? const <String>[]
              : List<String>.from(deleteFieldsRaw as List),
          transforms: transforms,
        );
      case 'delete':
        final id = json['documentId'];
        final version = json['expectedVersion'];
        if (id is! String || version is! int) {
          throw const FormatException('Delete operation is invalid.');
        }
        return DatabaseWriteOperation.delete(
          collectionCode: collectionCode,
          documentId: id,
          expectedVersion: version,
        );
      default:
        throw FormatException(
          'Unsupported Database write operation "$rawType".',
        );
    }
  }

  Map<String, dynamic> toJson() {
    final result = <String, dynamic>{
      'collectionCode': _normalizeCollectionCode(collectionCode),
      'type': switch (type) {
        DatabaseWriteOperationType.create => 'create',
        DatabaseWriteOperationType.update => 'update',
        DatabaseWriteOperationType.delete => 'delete',
      },
    };

    switch (type) {
      case DatabaseWriteOperationType.create:
        result['key'] = _normalizeKey(key ?? '');
        if (documentId != null) {
          result['documentId'] = _normalizeId(documentId!);
        }
        result['data'] = _normalizeMap(data, 'data');
        if (transforms != null && transforms!.isNotEmpty) {
          _validateTransforms(transforms!);
          result['transforms'] = transforms!
              .map((value) => value.toJson())
              .toList();
        }
        break;
      case DatabaseWriteOperationType.update:
        _validateFieldMutations();
        result['documentId'] = _normalizeId(documentId ?? '');
        result['expectedVersion'] = _normalizeVersion(expectedVersion ?? 0);
        result['setFields'] = setFields;
        result['deleteFields'] = deleteFields;
        result['transforms'] = transforms
            ?.map((value) => value.toJson())
            .toList();
        break;
      case DatabaseWriteOperationType.delete:
        result['documentId'] = _normalizeId(documentId ?? '');
        result['expectedVersion'] = _normalizeVersion(expectedVersion ?? 0);
        break;
    }
    return result;
  }

  void _validateFieldMutations() {
    final paths = <String>[];
    for (final field in (setFields ?? const <String, dynamic>{}).keys) {
      paths.add(DatabaseContractValidation.normalizeQueryFieldPath(field));
    }
    for (final field in deleteFields ?? const <String>[]) {
      paths.add(DatabaseContractValidation.normalizeQueryFieldPath(field));
    }
    for (final transform in transforms ?? const <DocumentFieldTransform>[]) {
      paths.add(
        DatabaseContractValidation.normalizeQueryFieldPath(transform.fieldPath),
      );
    }
    if (paths.isEmpty || paths.length > 100) {
      throw ArgumentError.value(
        paths.length,
        'fieldMutations',
        'Must contain between 1 and 100 field mutations.',
      );
    }

    final unique = <String>{};
    for (final path in paths) {
      if (!unique.add(path)) {
        throw ArgumentError('Field path "$path" is mutated more than once.');
      }
    }
    final sorted = paths.toList()..sort();
    for (var index = 0; index < sorted.length; index++) {
      for (var next = index + 1; next < sorted.length; next++) {
        if (sorted[next].startsWith('${sorted[index]}.')) {
          throw ArgumentError(
            'Field paths "${sorted[index]}" and "${sorted[next]}" overlap.',
          );
        }
      }
    }

    // Verify the complete update payload is JSON serializable before sending it.
    jsonEncode(<String, dynamic>{
      'setFields': setFields,
      'deleteFields': deleteFields,
      'transforms': transforms?.map((value) => value.toJson()).toList(),
    });
  }

  static void _validateTransforms(List<DocumentFieldTransform> values) {
    if (values.length > 100) {
      throw ArgumentError.value(
        values.length,
        'transforms',
        'Cannot exceed 100 field transforms.',
      );
    }
    final paths = values
        .map(
          (value) => DatabaseContractValidation.normalizeQueryFieldPath(
            value.fieldPath,
          ),
        )
        .toList(growable: false);
    final unique = <String>{};
    for (final path in paths) {
      if (!unique.add(path)) {
        throw ArgumentError(
          'Field path "$path" is transformed more than once.',
        );
      }
    }
    final sorted = paths.toList()..sort();
    for (var index = 0; index < sorted.length; index++) {
      for (var next = index + 1; next < sorted.length; next++) {
        if (sorted[next].startsWith('${sorted[index]}.')) {
          throw ArgumentError(
            'Field paths "${sorted[index]}" and "${sorted[next]}" overlap.',
          );
        }
      }
    }
    jsonEncode(values.map((value) => value.toJson()).toList());
  }

  static String _normalizeCollectionCode(String value) =>
      CollectionsService.normalizeCollectionCode(value);

  static String _normalizeKey(String value) {
    final normalized = value.trim();
    if (normalized.isEmpty ||
        normalized.length > 200 ||
        DatabaseContractValidation.containsControlCharacters(normalized)) {
      throw ArgumentError.value(
        value,
        'key',
        'Must be 1..200 characters without control characters.',
      );
    }
    return normalized;
  }

  static String _normalizeId(String value) =>
      DatabaseContractValidation.normalizeGuid(value, 'documentId');

  static int _normalizeVersion(int value) {
    if (value < 1 || value >= 0x7fffffff) {
      throw ArgumentError.value(
        value,
        'expectedVersion',
        'Must be a positive 32-bit version below Int32.MaxValue.',
      );
    }
    return value;
  }

  static Map<String, dynamic> _normalizeMap(
    Map<String, dynamic>? value,
    String name,
  ) {
    if (value == null) {
      throw ArgumentError.value(value, name, 'Cannot be null.');
    }
    try {
      final decoded = jsonDecode(jsonEncode(value));
      if (decoded is! Map<String, dynamic>) {
        throw FormatException('$name must be a JSON object.');
      }
      return Map<String, dynamic>.unmodifiable(decoded);
    } on JsonUnsupportedObjectError catch (error) {
      throw FormatException('$name must be JSON serializable: $error');
    }
  }
}
