import 'package:flutter_test/flutter_test.dart';
import 'package:mebabl_database/mebabl_database.dart';

void main() {
  const documentId = '00000000-0000-0000-0000-000000000001';

  test(
    'multi-collection transaction serializes create and transformed update',
    () {
      final operations = <DatabaseWriteOperation>[
        DatabaseWriteOperation.create(
          collectionCode: 'orders',
          key: 'order-1',
          data: {'status': 'pending'},
        ),
        DatabaseWriteOperation.update(
          collectionCode: 'inventory',
          documentId: documentId,
          expectedVersion: 4,
          setFields: {'lastOrder.status': 'reserved'},
          transforms: [
            DocumentFieldTransform.increment('available', -1),
            DocumentFieldTransform.serverTimestamp('updatedAt'),
          ],
        ),
      ];

      expect(operations[0].toJson(), {
        'collectionCode': 'orders',
        'type': 'create',
        'key': 'order-1',
        'data': {'status': 'pending'},
      });
      expect(operations[1].toJson(), {
        'collectionCode': 'inventory',
        'type': 'update',
        'documentId': documentId,
        'expectedVersion': 4,
        'setFields': {'lastOrder.status': 'reserved'},
        'deleteFields': <String>[],
        'transforms': [
          {'fieldPath': 'available', 'type': 'increment', 'operand': -1},
          {'fieldPath': 'updatedAt', 'type': 'serverTimestamp'},
        ],
      });
    },
  );

  test('create operation accepts server-side transforms', () {
    final operation = DatabaseWriteOperation.create(
      collectionCode: 'orders',
      key: 'order-2',
      data: {'status': 'created'},
      transforms: [
        DocumentFieldTransform.serverTimestamp('createdAt'),
        DocumentFieldTransform.increment('metrics.attempts', 1),
      ],
    );

    expect(operation.toJson()['transforms'], [
      {'fieldPath': 'createdAt', 'type': 'serverTimestamp'},
      {'fieldPath': 'metrics.attempts', 'type': 'increment', 'operand': 1},
    ]);
  });

  test('create transforms reject overlapping paths', () {
    expect(
      () => DatabaseWriteOperation.create(
        collectionCode: 'orders',
        key: 'order-3',
        data: {'status': 'created'},
        transforms: [
          DocumentFieldTransform.serverTimestamp('metadata'),
          DocumentFieldTransform.increment('metadata.attempts', 1),
        ],
      ),
      throwsArgumentError,
    );
  });

  test('transaction update rejects overlapping field mutations', () {
    expect(
      () => DatabaseWriteOperation.update(
        collectionCode: 'profiles',
        documentId: documentId,
        expectedVersion: 1,
        setFields: {
          'profile': {'name': 'A'},
        },
        deleteFields: ['profile.name'],
      ),
      throwsArgumentError,
    );
  });

  test('transaction create keys are scoped by collection', () {
    final first = DatabaseWriteOperation.create(
      collectionCode: 'orders',
      key: 'shared-key',
      data: {'status': 'pending'},
    );
    final second = DatabaseWriteOperation.create(
      collectionCode: 'inventory',
      key: 'shared-key',
      data: {'sku': 'x'},
    );

    expect(first.toJson()['key'], second.toJson()['key']);
    expect(first.collectionCode, isNot(second.collectionCode));
  });

  test('update requires at least one non-overlapping field mutation', () {
    expect(
      () => DatabaseWriteOperation.update(
        collectionCode: 'profiles',
        documentId: documentId,
        expectedVersion: 2,
      ),
      throwsArgumentError,
    );
  });

  test('transaction response parses result order and document versions', () {
    final response = DatabaseTransactionResponse.fromJson({
      'results': [
        {
          'index': 0,
          'collectionCode': 'inventory',
          'type': 2,
          'documentId': documentId,
          'version': 5,
          'isDeleted': false,
        },
      ],
    });

    expect(response.results.single.collectionCode, 'inventory');
    expect(response.results.single.type, DatabaseWriteOperationType.update);
    expect(response.results.single.version, 5);
  });
}
