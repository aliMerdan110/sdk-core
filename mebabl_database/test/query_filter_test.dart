import 'package:flutter_test/flutter_test.dart';
import 'package:mebabl_database/mebabl_database.dart';

void main() {
  test('QueryFilter serializes correctly', () {
    final filter = QueryFilter(
      field: 'category',
      operator: QueryOperator.equal,
      value: 'test',
    );

    final json = filter.toJson();
    expect(json['field'], 'category');
    expect(json['operator'], 'Equal');
    expect(json['value'], 'test');
  });

  test('all query operators serialize with supported value types', () {
    final cases = <QueryOperator, Object>{
      QueryOperator.equal: 'test',
      QueryOperator.notEqual: 100,
      QueryOperator.greaterThan: 100,
      QueryOperator.greaterThanOrEqual: 100,
      QueryOperator.lessThan: 100,
      QueryOperator.lessThanOrEqual: 100,
      QueryOperator.contains: 'test',
      QueryOperator.startsWith: 'test',
      QueryOperator.endsWith: 'test',
      QueryOperator.arrayContains: 'featured',
      QueryOperator.arrayContainsAny: ['featured', 'sale'],
      QueryOperator.inList: ['draft', 'published'],
      QueryOperator.notIn: [0, 1],
    };

    for (final entry in cases.entries) {
      final filter = QueryFilter(
        field: 'value',
        operator: entry.key,
        value: entry.value,
      );
      final json = filter.toJson();
      expect(json['operator'], isA<String>());
      expect(json['operator'], isNotEmpty);
      expect(json['value'], entry.value);
    }
  });

  test('collection operators serialize using backend enum names', () {
    expect(
      QueryFilter(
        field: 'tags',
        operator: QueryOperator.arrayContains,
        value: 'sale',
      ).toJson(),
      {'field': 'tags', 'operator': 'ArrayContains', 'value': 'sale'},
    );
    expect(
      QueryFilter(
        field: 'tags',
        operator: QueryOperator.arrayContainsAny,
        value: ['sale', 'new'],
      ).toJson()['operator'],
      'ArrayContainsAny',
    );
    expect(
      QueryFilter(
        field: 'status',
        operator: QueryOperator.inList,
        value: ['draft', 'live'],
      ).toJson()['operator'],
      'In',
    );
    expect(
      QueryFilter(
        field: 'status',
        operator: QueryOperator.notIn,
        value: ['deleted'],
      ).toJson()['operator'],
      'NotIn',
    );
  });

  test('collection operators enforce scalar arrays and operand limits', () {
    expect(
      () => QueryFilter(
        field: 'tags',
        operator: QueryOperator.arrayContainsAny,
        value: 'sale',
      ).toJson(),
      throwsArgumentError,
    );
    expect(
      () => QueryFilter(
        field: 'status',
        operator: QueryOperator.inList,
        value: List<String>.filled(11, 'x'),
      ).toJson(),
      throwsArgumentError,
    );
    expect(
      () => QueryFilter(
        field: 'status',
        operator: QueryOperator.notIn,
        value: ['x', null],
      ).toJson(),
      throwsArgumentError,
    );
  });

  test('string operators reject numeric values', () {
    for (final operator in <QueryOperator>[
      QueryOperator.contains,
      QueryOperator.startsWith,
      QueryOperator.endsWith,
    ]) {
      final filter = QueryFilter(field: 'name', operator: operator, value: 100);
      expect(() => filter.toJson(), throwsArgumentError);
    }
  });

  test('comparison operators reject non-numeric values', () {
    for (final operator in <QueryOperator>[
      QueryOperator.greaterThan,
      QueryOperator.greaterThanOrEqual,
      QueryOperator.lessThan,
      QueryOperator.lessThanOrEqual,
    ]) {
      final filter = QueryFilter(
        field: 'price',
        operator: operator,
        value: '100',
      );
      expect(() => filter.toJson(), throwsArgumentError);
    }
  });

  test('QueryFilter accepts nested and Unicode JSON field paths', () {
    final nested = QueryFilter(
      field: ' shipping.address.city ',
      operator: QueryOperator.equal,
      value: 'Najaf',
    );
    expect(nested.toJson()['field'], 'shipping.address.city');

    final unicode = QueryFilter(
      field: 'ملف.مدينة.عنوان',
      operator: QueryOperator.equal,
      value: 'النجف',
    );
    expect(unicode.toJson()['field'], 'ملف.مدينة.عنوان');
  });

  test('QueryFilter rejects malformed nested field paths', () {
    for (final field in <String>[
      'shipping..city',
      '.shipping',
      'shipping.',
      'shipping.1city',
      List<String>.filled(9, 'a').join('.'),
    ]) {
      final filter = QueryFilter(
        field: field,
        operator: QueryOperator.equal,
        value: 'Najaf',
      );
      expect(() => filter.toJson(), throwsArgumentError, reason: field);
    }
  });

  test('QueryFilter rejects non-finite numeric values', () {
    final filter = QueryFilter(
      field: 'price',
      operator: QueryOperator.equal,
      value: double.infinity,
    );
    expect(() => filter.toJson(), throwsArgumentError);
  });
}
