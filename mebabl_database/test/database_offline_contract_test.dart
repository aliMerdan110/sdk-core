import 'package:flutter_test/flutter_test.dart';
import 'package:mebabl_database/mebabl_database.dart';

void main() {
  const projectId = '11111111-1111-4111-8111-111111111111';
  const accountId = '22222222-2222-4222-8222-222222222222';
  const documentId = '33333333-3333-4333-8333-333333333333';

  test('offline options are always scoped by Project and Account', () {
    final options = DatabaseOfflineOptions.forProjectAccount(
      projectId: projectId,
      accountId: accountId,
      databaseName: 'customer-cache.db',
    );

    options.validate();
    expect(options.accountScope, '$projectId:$accountId');
    expect(options.databaseName, 'customer-cache.db');
  });

  test('offline options reject an invalid Project or Account scope', () {
    expect(
      () => DatabaseOfflineOptions.forProjectAccount(
        projectId: 'not-a-guid',
        accountId: accountId,
      ),
      throwsArgumentError,
    );
    expect(
      () => DatabaseOfflineOptions.forProjectAccount(
        projectId: projectId,
        accountId: accountId,
        databaseName: '../shared.db',
      ).validate(),
      throwsArgumentError,
    );
  });

  test(
    'interactive transaction read dependencies serialize an absent read',
    () {
      final dependency = DatabaseTransactionReadDependency(
        collectionCode: 'Products',
        documentId: documentId,
        expectedVersion: null,
      );

      expect(dependency.toJson(), {
        'collectionCode': 'products',
        'documentId': documentId,
        'expectedVersion': null,
      });
    },
  );

  test('interactive transaction read dependencies reject invalid versions', () {
    expect(
      () => DatabaseTransactionReadDependency(
        collectionCode: 'products',
        documentId: documentId,
        expectedVersion: 0,
      ),
      throwsArgumentError,
    );
  });

  test('Document preserves offline source and pending-write metadata', () {
    final document = Document.fromJson({
      'id': documentId,
      'key': 'cached-product',
      'data': {'name': 'Cached'},
      'version': 3,
      'createdAt': '2026-12-10T08:00:00Z',
      'updatedAt': null,
      'isFromCache': true,
      'hasPendingWrites': true,
    });

    expect(document.isFromCache, isTrue);
    expect(document.hasPendingWrites, isTrue);
    expect(document.toJson()['isFromCache'], isTrue);
    expect(document.toJson()['hasPendingWrites'], isTrue);
  });

  test('QueryPage can be marked as a cached snapshot', () {
    final page = QueryPage(
      collectionCode: 'products',
      items: const [],
      hasMore: false,
      nextPageToken: null,
      nextOffset: null,
    ).asFromCache();

    expect(page.isFromCache, isTrue);
  });
}
