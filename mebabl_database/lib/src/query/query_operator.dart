/// JSON document query operators supported by the Babilo Database API.
enum QueryOperator {
  equal,
  notEqual,
  greaterThan,
  greaterThanOrEqual,
  lessThan,
  lessThanOrEqual,
  contains,
  startsWith,
  endsWith,
  arrayContains,
  arrayContainsAny,
  inList,
  notIn,
}
