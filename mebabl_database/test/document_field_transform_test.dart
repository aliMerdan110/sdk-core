import 'package:flutter_test/flutter_test.dart';
import 'package:mebabl_database/mebabl_database.dart';

void main() {
  test('increment transform serializes an explicit numeric operation', () {
    final transform = DocumentFieldTransform.increment('stats.views', 2);
    expect(transform.toJson(), {
      'fieldPath': 'stats.views',
      'type': 'increment',
      'operand': 2,
    });
  });

  test('increment accepts finite fractional and large floating values', () {
    expect(
      DocumentFieldTransform.increment('stats.score', 1.25).toJson()['operand'],
      1.25,
    );
    expect(
      () => DocumentFieldTransform.increment('stats.score', double.nan),
      throwsArgumentError,
    );
  });

  test('arrayUnion transform serializes JSON values', () {
    final transform = DocumentFieldTransform.arrayUnion('tags', <Object?>[
      'sale',
      3,
      {'code': 'x'},
    ]);
    expect(transform.toJson(), {
      'fieldPath': 'tags',
      'type': 'arrayUnion',
      'values': [
        'sale',
        3,
        {'code': 'x'},
      ],
    });
  });

  test('serverTimestamp has no client supplied timestamp', () {
    expect(DocumentFieldTransform.serverTimestamp('updatedAt').toJson(), {
      'fieldPath': 'updatedAt',
      'type': 'serverTimestamp',
    });
  });

  test('field transforms reject malformed paths and non-finite numbers', () {
    expect(
      () => DocumentFieldTransform.serverTimestamp('profile..updatedAt'),
      throwsArgumentError,
    );
    expect(
      () => DocumentFieldTransform.increment('count', double.infinity),
      throwsArgumentError,
    );
  });
}
