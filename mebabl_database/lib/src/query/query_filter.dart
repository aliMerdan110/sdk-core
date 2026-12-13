import '../common/database_contract_validation.dart';
import 'query_operator.dart';

/// A JSON field filter evaluated by the server-side PostgreSQL query engine.
///
/// ArrayContainsAny, In and NotIn accept a list of at most ten scalar values.
/// The name `inList` is used because `in` is a Dart language keyword.
class QueryFilter {
  static const int maximumArrayOperands = 10;

  final String field;
  final QueryOperator operator;
  final Object? value;

  const QueryFilter({
    required this.field,
    required this.operator,
    required this.value,
  });

  void validate() {
    DatabaseContractValidation.normalizeQueryFieldPath(field);
    final filterValue = value;

    switch (operator) {
      case QueryOperator.arrayContains:
        _requireScalar(filterValue, 'ArrayContains');
        return;

      case QueryOperator.arrayContainsAny:
      case QueryOperator.inList:
      case QueryOperator.notIn:
        _requireScalarList(
          filterValue,
          operator == QueryOperator.arrayContainsAny
              ? 'ArrayContainsAny'
              : operator == QueryOperator.inList
              ? 'In'
              : 'NotIn',
          rejectNull: operator == QueryOperator.notIn,
        );
        return;

      case QueryOperator.greaterThan:
      case QueryOperator.greaterThanOrEqual:
      case QueryOperator.lessThan:
      case QueryOperator.lessThanOrEqual:
        if (filterValue is! num) {
          throw ArgumentError('Comparison operators require a numeric value.');
        }
        _requireFiniteNumber(filterValue);
        return;

      case QueryOperator.contains:
      case QueryOperator.startsWith:
      case QueryOperator.endsWith:
        if (filterValue is! String) {
          throw ArgumentError('String operators require a string value.');
        }
        if (filterValue.isEmpty || filterValue.length > 256) {
          throw ArgumentError('String operators require 1 to 256 characters.');
        }
        return;

      case QueryOperator.equal:
      case QueryOperator.notEqual:
        _requireScalar(filterValue, 'Equality');
        return;
    }
  }

  Map<String, dynamic> toJson() {
    validate();
    return {
      'field': field.trim(),
      'operator': _operatorToApiValue(operator),
      'value': value,
    };
  }

  static void _requireScalar(Object? value, String operation) {
    if (value != null && value is! String && value is! num && value is! bool) {
      throw ArgumentError('$operation requires a scalar JSON operand.');
    }
    if (value is num) _requireFiniteNumber(value);
  }

  static void _requireScalarList(
    Object? value,
    String operation, {
    required bool rejectNull,
  }) {
    if (value is! List ||
        value.isEmpty ||
        value.length > maximumArrayOperands) {
      throw ArgumentError(
        '$operation requires a list containing 1 to $maximumArrayOperands scalar values.',
      );
    }
    for (final item in value) {
      _requireScalar(item, operation);
      if (rejectNull && item == null) {
        throw ArgumentError('NotIn does not accept null operands.');
      }
    }
  }

  static void _requireFiniteNumber(num value) {
    if (value is double && !value.isFinite) {
      throw ArgumentError('Query filter numeric values must be finite.');
    }
  }

  String _operatorToApiValue(QueryOperator value) {
    switch (value) {
      case QueryOperator.equal:
        return 'Equal';
      case QueryOperator.notEqual:
        return 'NotEqual';
      case QueryOperator.greaterThan:
        return 'GreaterThan';
      case QueryOperator.greaterThanOrEqual:
        return 'GreaterThanOrEqual';
      case QueryOperator.lessThan:
        return 'LessThan';
      case QueryOperator.lessThanOrEqual:
        return 'LessThanOrEqual';
      case QueryOperator.contains:
        return 'Contains';
      case QueryOperator.startsWith:
        return 'StartsWith';
      case QueryOperator.endsWith:
        return 'EndsWith';
      case QueryOperator.arrayContains:
        return 'ArrayContains';
      case QueryOperator.arrayContainsAny:
        return 'ArrayContainsAny';
      case QueryOperator.inList:
        return 'In';
      case QueryOperator.notIn:
        return 'NotIn';
    }
  }
}
