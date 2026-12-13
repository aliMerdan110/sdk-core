import 'package:flutter_test/flutter_test.dart';
import 'package:mebabl_database/mebabl_database.dart';

void main() {
  const documentId = '00000000-0000-0000-0000-000000000001';

  test('batch update serializes the backend GUID and operation contract', () {
    final operation = BatchWriteDocumentOperation.update(
      documentId: documentId.toUpperCase(),
      key: 'product-1',
      data: {'name': 'Updated'},
      expectedVersion: 3,
    );

    expect(operation.toJson(), {
      'type': 'update',
      'documentId': documentId,
      'key': 'product-1',
      'data': {'name': 'Updated'},
      'expectedVersion': 3,
    });
  });

  test('batch update rejects non-GUID document ids before network I/O', () {
    final operation = BatchWriteDocumentOperation.update(
      documentId: 'not-a-guid',
      key: 'product-1',
      data: {'name': 'Updated'},
      expectedVersion: 3,
    );

    expect(operation.toJson, throwsArgumentError);
  });

  test('batch response parses numeric backend enum values', () {
    final response = BatchWriteDocumentsResponse.fromJson({
      'collectionCode': 'products',
      'results': [
        {
          'index': 0,
          'type': 1,
          'documentId': documentId,
          'version': 1,
          'isDeleted': false,
        },
      ],
    });

    expect(response.collectionCode, 'products');
    expect(response.results.single.type, BatchWriteOperationType.create);
    expect(response.results.single.documentId, documentId);
  });

  test('batch response rejects missing result items', () {
    expect(
      () => BatchWriteDocumentsResponse.fromJson({
        'collectionCode': 'products',
        'results': <dynamic>[],
      }),
      throwsFormatException,
    );
  });
}
