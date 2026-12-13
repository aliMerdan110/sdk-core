import 'package:flutter_test/flutter_test.dart';
import 'package:mebabl_database/mebabl_database.dart';

void main() {
  test('document snapshot exposes existing and missing documents', () {
    final document = Document(
      id: '00000000-0000-0000-0000-000000000001',
      key: 'p1',
      data: const {'name': 'Product'},
      version: 1,
      createdAt: DateTime.utc(2026, 12, 9),
      updatedAt: null,
    );

    final existing = DocumentSnapshot(document: document, isInitial: true);
    final missing = DocumentSnapshot(document: null, isInitial: false);

    expect(existing.exists, isTrue);
    expect(existing.data?['name'], 'Product');
    expect(existing.version, 1);
    expect(missing.exists, isFalse);
    expect(missing.document, isNull);
  });

  test('query snapshot delegates result metadata to its QueryPage', () {
    final page = QueryPage(
      collectionCode: 'products',
      items: const [],
      hasMore: false,
      nextPageToken: null,
      nextOffset: null,
    );
    final snapshot = QuerySnapshot(page: page, isInitial: true);

    expect(snapshot.page.collectionCode, 'products');
    expect(snapshot.isEmpty, isTrue);
    expect(snapshot.isInitial, isTrue);
  });
}
