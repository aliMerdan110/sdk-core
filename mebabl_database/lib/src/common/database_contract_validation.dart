/// Shared validation rules for values whose wire format is defined by the
/// Database API contract.
///
/// Keep these checks aligned with the backend's System.Guid binding and
/// char.IsControl validation so invalid requests fail before network I/O.
class DatabaseContractValidation {
  DatabaseContractValidation._();

  static final RegExp _guidPattern = RegExp(
    r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
  );

  static final RegExp _queryPathSegmentPattern = RegExp(
    r'^[\p{L}_][\p{L}\p{N}_-]{0,63}$',
    unicode: true,
  );

  static final RegExp _strongVersionPattern = RegExp(r'^[1-9][0-9]*$');

  static final RegExp _pageTokenPattern = RegExp(r'^[A-Za-z0-9_-]+$');

  static bool isGuid(String? value) {
    if (value == null) return false;
    final normalized = value.trim();
    return _guidPattern.hasMatch(normalized) &&
        normalized.toLowerCase() != '00000000-0000-0000-0000-000000000000';
  }

  static int parseStrongEtagVersion(String? etag) {
    if (etag == null) {
      throw const FormatException(
        'The backend update response did not include a document ETag.',
      );
    }

    final value = etag.trim();
    if (value.length < 3 ||
        value.toUpperCase().startsWith('W/') ||
        value[0] != '"' ||
        value[value.length - 1] != '"') {
      throw const FormatException(
        'The backend returned an invalid document ETag.',
      );
    }

    final versionText = value.substring(1, value.length - 1);
    if (!_strongVersionPattern.hasMatch(versionText)) {
      throw const FormatException(
        'The backend returned an invalid document version ETag.',
      );
    }

    final version = int.tryParse(versionText);
    if (version == null || version < 1 || version > 0x7fffffff) {
      throw const FormatException(
        'The backend returned an invalid document version ETag.',
      );
    }
    return version;
  }

  /// Matches the backend's opaque URL-safe Base64 cursor-token contract.
  static bool isValidPageToken(String? value) =>
      value != null && _pageTokenPattern.hasMatch(value);

  static String normalizeGuid(String value, String parameterName) {
    final normalized = value.trim();
    if (!_guidPattern.hasMatch(normalized) ||
        normalized == '00000000-0000-0000-0000-000000000000') {
      throw ArgumentError.value(
        value,
        parameterName,
        'Must be a GUID in the standard 8-4-4-4-12 format.',
      );
    }
    return normalized.toLowerCase();
  }

  /// Matches the backend QueryFieldPathValidator contract.
  ///
  /// A path consists of one to eight dot-separated JSON object properties.
  /// Each segment starts with a letter or underscore and then contains only
  /// letters, digits, underscores, or hyphens.
  static bool isValidQueryFieldPath(String? value) {
    if (value == null) return false;
    final normalized = value.trim();
    if (normalized.isEmpty ||
        normalized.length > 128 ||
        containsControlCharacters(normalized)) {
      return false;
    }

    final segments = normalized.split('.');
    if (segments.isEmpty || segments.length > 8) return false;

    return segments.every(_queryPathSegmentPattern.hasMatch);
  }

  static String normalizeQueryFieldPath(String value) {
    final normalized = value.trim();
    if (!isValidQueryFieldPath(normalized)) {
      throw ArgumentError.value(
        value,
        'field',
        'Must be a valid dot-separated JSON field path with up to eight segments.',
      );
    }
    return normalized;
  }

  /// Mirrors .NET char.IsControl for Unicode control characters (category Cc).
  static bool containsControlCharacters(String value) {
    for (final unit in value.codeUnits) {
      if (unit <= 0x1f || (unit >= 0x7f && unit <= 0x9f)) {
        return true;
      }
    }
    return false;
  }
}
