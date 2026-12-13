import 'package:flutter_test/flutter_test.dart';
import 'package:mebabl_database/mebabl_database.dart';

void main() {
  test('parses document change metadata without document data', () {
    final event = DatabaseRealtimeEvent.fromJson('documentChanged', {
      'eventId': '00000000-0000-0000-0000-000000000010',
      'projectId': '00000000-0000-0000-0000-000000000001',
      'collectionId': '00000000-0000-0000-0000-000000000002',
      'collectionCode': 'products',
      'documentId': '00000000-0000-0000-0000-000000000003',
      'version': 3,
      'changeType': 'updated',
    });

    expect(event.type, 'documentChanged');
    expect(event.collectionCode, 'products');
    expect(event.version, 3);
    expect(event.changeType, 'updated');
  });

  test('rejects malformed realtime versions', () {
    expect(
      () => DatabaseRealtimeEvent.fromJson('documentChanged', {
        'collectionCode': 'products',
        'version': '3',
      }),
      throwsFormatException,
    );
  });

  test('parses subscription revocation events', () {
    final event = DatabaseRealtimeEvent.fromJson('subscriptionRevoked', {
      'subscriptionId': 'collection:products',
    });
    expect(event.subscriptionId, 'collection:products');
  });
  test('parses collection invalidation without document-level metadata', () {
    final event = DatabaseRealtimeEvent.fromJson('collectionInvalidated', {
      'eventId': '00000000-0000-0000-0000-000000000011',
      'projectId': '00000000-0000-0000-0000-000000000001',
      'collectionCode': 'products',
    });

    expect(event.type, 'collectionInvalidated');
    expect(event.collectionCode, 'products');
    expect(event.documentId, isNull);
    expect(event.version, isNull);
    expect(event.changeType, isNull);
  });
}
