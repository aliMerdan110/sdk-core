import 'package:flutter_test/flutter_test.dart';
import 'package:mebabl_database/mebabl_database.dart';

void main() {
  final createdAt = DateTime.utc(2026, 1, 1);

  List<Document> documents() => [
    Document(
      id: '00000000-0000-0000-0000-000000000001',
      key: 'product-a',
      data: {
        'name': 'Phone',
        'status': 'published',
        'tags': ['featured', 'sale'],
        'shipping': {'city': 'Najaf'},
      },
      version: 2,
      createdAt: createdAt,
      updatedAt: null,
      hasPendingWrites: true,
    ),
    Document(
      id: '00000000-0000-0000-0000-000000000002',
      key: 'product-b',
      data: {
        'name': 'Laptop',
        'status': 'draft',
        'tags': ['new'],
        'shipping': {'city': 'Baghdad'},
      },
      version: 1,
      createdAt: createdAt.add(const Duration(minutes: 1)),
      updatedAt: null,
    ),
    Document(
      id: '00000000-0000-0000-0000-000000000003',
      key: 'archive-a',
      data: {
        'name': 'Archived item',
        'status': 'archived',
        'tags': <String>[],
        'shipping': {'city': 'Najaf'},
      },
      version: 1,
      createdAt: createdAt.add(const Duration(minutes: 2)),
      updatedAt: null,
    ),
  ];

  test('local evaluator supports array, In, NotIn and nested path filters', () {
    final page = LocalQueryEvaluator.evaluate(
      request: QueryRequest(
        collectionCode: 'products',
        filters: [
          QueryFilter(
            field: 'tags',
            operator: QueryOperator.arrayContains,
            value: 'sale',
          ),
          QueryFilter(
            field: 'status',
            operator: QueryOperator.inList,
            value: ['published', 'draft'],
          ),
          QueryFilter(
            field: 'shipping.city',
            operator: QueryOperator.equal,
            value: 'Najaf',
          ),
        ],
      ),
      documents: documents(),
    );

    expect(page.items, hasLength(1));
    expect(page.items.single.key, 'product-a');
    expect(page.isFromCache, isTrue);
    expect(page.isPartialCache, isTrue);
    expect(page.items.single.hasPendingWrites, isTrue);
  });

  test('local evaluator supports ArrayContainsAny and NotIn', () {
    final page = LocalQueryEvaluator.evaluate(
      request: QueryRequest(
        collectionCode: 'products',
        filters: [
          QueryFilter(
            field: 'tags',
            operator: QueryOperator.arrayContainsAny,
            value: ['new', 'sale'],
          ),
          QueryFilter(
            field: 'status',
            operator: QueryOperator.notIn,
            value: ['archived'],
          ),
        ],
      ),
      documents: documents(),
    );

    expect(
      page.items.map((item) => item.key),
      containsAll(['product-a', 'product-b']),
    );
    expect(page.items, hasLength(2));
  });

  test('local evaluator applies key search and offset/limit', () {
    final page = LocalQueryEvaluator.evaluate(
      request: QueryRequest(
        collectionCode: 'products',
        search: 'product',
        offset: 1,
        limit: 1,
      ),
      documents: documents(),
    );

    expect(page.items, hasLength(1));
    expect(page.items.single.key, 'product-a');
    expect(page.hasMore, isFalse);
    expect(page.nextOffset, isNull);
  });

  test('local evaluator refuses opaque server cursor tokens', () {
    expect(
      () => LocalQueryEvaluator.evaluate(
        request: QueryRequest(
          collectionCode: 'products',
          pageToken: 'opaque-server-token',
        ),
        documents: documents(),
      ),
      throwsUnsupportedError,
    );
  });
}
