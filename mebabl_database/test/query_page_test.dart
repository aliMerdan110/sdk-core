import 'package:flutter_test/flutter_test.dart';
import 'package:mebabl_database/mebabl_database.dart';

void main() {
  test('QueryPage parses the collection-code response contract', () {
    final page = QueryPage.fromJson({
      'collectionCode': 'products',
      'items': [
        {
          'id': '00000000-0000-0000-0000-000000000001',
          'key': 'product-1',
          'data': {'name': 'Product'},
          'version': 2,
          'createdAt': '2026-01-01T00:00:00Z',
          'updatedAt': '2026-01-02T00:00:00Z',
        },
      ],
      'hasMore': false,
      'nextPageToken': null,
      'nextOffset': null,
    });

    expect(page.collectionCode, 'products');
    expect(page.items.single.key, 'product-1');
    expect(page.items.single.version, 2);
    expect(page.hasMore, isFalse);
  });

  test('QueryPage rejects legacy collectionId response', () {
    expect(
      () => QueryPage.fromJson({
        'collectionId': '00000000-0000-0000-0000-000000000001',
        'items': [],
        'hasMore': false,
      }),
      throwsFormatException,
    );
  });

  test('QueryPage requires exactly one continuation when more data exists', () {
    expect(
      () => QueryPage(
        collectionCode: 'products',
        items: const [],
        hasMore: true,
        nextPageToken: null,
        nextOffset: null,
      ),
      throwsFormatException,
    );

    expect(
      () => QueryPage(
        collectionCode: 'products',
        items: const [],
        hasMore: true,
        nextPageToken: 'cursor',
        nextOffset: 10,
      ),
      throwsFormatException,
    );
  });

  test('QueryPage parses cache metadata and rejects invalid flag types', () {
    final page = QueryPage.fromJson({
      'collectionCode': 'products',
      'items': [],
      'hasMore': false,
      'nextPageToken': null,
      'nextOffset': null,
      'isFromCache': true,
      'isPartialCache': true,
    });
    expect(page.isFromCache, isTrue);
    expect(page.isPartialCache, isTrue);

    expect(
      () => QueryPage.fromJson({
        'collectionCode': 'products',
        'items': [],
        'hasMore': false,
        'nextPageToken': null,
        'nextOffset': null,
        'isFromCache': 'yes',
      }),
      throwsFormatException,
    );
  });

  test('asFromCache marks every query item as cached', () {
    final page = QueryPage(
      collectionCode: 'products',
      items: [
        QueryResult(
          id: '00000000-0000-0000-0000-000000000001',
          key: 'cached-product',
          data: const {'name': 'Cached'},
          version: 1,
          createdAt: DateTime.utc(2026),
          updatedAt: null,
        ),
      ],
      hasMore: false,
      nextPageToken: null,
      nextOffset: null,
    ).asFromCache();

    expect(page.isFromCache, isTrue);
    expect(page.items.single.isFromCache, isTrue);
  });

  test('terminal QueryPage rejects continuation values', () {
    expect(
      () => QueryPage(
        collectionCode: 'products',
        items: const [],
        hasMore: false,
        nextPageToken: 'stale-cursor',
        nextOffset: null,
      ),
      throwsFormatException,
    );
  });
}
