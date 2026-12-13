import 'package:flutter_test/flutter_test.dart';
import 'package:mebabl_database/src/common/database_contract_validation.dart';
import 'package:mebabl_database/mebabl_database.dart';

void main() {
  const documentId = '00000000-0000-0000-0000-000000000001';

  test('Document parses the backend document response contract', () {
    final document = Document.fromJson({
      'id': documentId,
      'key': 'product-1',
      'data': {'name': 'Product'},
      'version': 1,
      'createdAt': '2026-12-09T10:00:00Z',
      'updatedAt': null,
    });

    expect(document.id, documentId);
    expect(document.key, 'product-1');
    expect(document.data['name'], 'Product');
    expect(document.version, 1);
    expect(document.updatedAt, isNull);
  });

  test('Database ETag parser accepts strong positive integer versions', () {
    expect(DatabaseContractValidation.parseStrongEtagVersion('"1"'), 1);
    expect(
      DatabaseContractValidation.parseStrongEtagVersion('"2147483647"'),
      2147483647,
    );
  });

  test(
    'Database ETag parser rejects weak, unquoted, noncanonical, and invalid versions',
    () {
      for (final etag in <String?>[
        null,
        'W/"2"',
        '2',
        '"0"',
        '"02"',
        '"+2"',
        '"2147483648"',
        '"2", "3"',
      ]) {
        expect(
          () => DatabaseContractValidation.parseStrongEtagVersion(etag),
          throwsFormatException,
          reason: '$etag',
        );
      }
    },
  );

  test('Document rejects a non-GUID backend id', () {
    expect(
      () => Document.fromJson({
        'id': 'document-1',
        'key': 'product-1',
        'data': <String, dynamic>{},
        'version': 1,
        'createdAt': '2026-12-09T10:00:00Z',
        'updatedAt': null,
      }),
      throwsFormatException,
    );
  });
}
