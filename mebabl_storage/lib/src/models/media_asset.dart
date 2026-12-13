import 'media_enums.dart';

/// Safe, Project-scoped metadata for one original MediaAsset.
///
/// The model intentionally contains no provider name, physical storage key,
/// bucket key, or storage credential.
class MebablMediaAsset {
  final String id;
  final MebablMediaKind kind;
  final MebablMediaVisibility visibility;
  final MebablMediaProcessingStatus status;
  final String originalFileName;
  final String originalContentType;
  final int originalSizeBytes;
  final String? sha256Hash;
  final int? width;
  final int? height;
  final int? durationMilliseconds;
  final String? failureCode;
  final String? failureMessage;
  final DateTime createdAt;

  /// Absolute, validated API content route when parsed by MebablStorageService.
  /// Use createDeliveryLink for protected content before fetching this route.
  final String? originalContentUrl;
  final List<MebablMediaVariant> variants;

  const MebablMediaAsset({
    required this.id,
    required this.kind,
    required this.visibility,
    required this.status,
    required this.originalFileName,
    required this.originalContentType,
    required this.originalSizeBytes,
    required this.createdAt,
    this.sha256Hash,
    this.width,
    this.height,
    this.durationMilliseconds,
    this.failureCode,
    this.failureMessage,
    this.originalContentUrl,
    this.variants = const [],
  });

  bool get isReady => status == MebablMediaProcessingStatus.ready;

  factory MebablMediaAsset.fromJson(
    Map<String, dynamic> json, {
    String Function(String value)? resolveUrl,
  }) {
    final rawVariants = _value(json, 'variants');
    if (rawVariants != null && rawVariants is! List) {
      throw const FormatException('The media variants collection is invalid.');
    }

    return MebablMediaAsset(
      id: _requiredString(json, 'id'),
      kind: MebablMediaKind.fromJson(_value(json, 'kind')),
      visibility: MebablMediaVisibility.fromJson(_value(json, 'visibility')),
      status: MebablMediaProcessingStatus.fromJson(_value(json, 'status')),
      originalFileName: _requiredString(json, 'originalFileName'),
      originalContentType: _requiredString(json, 'originalContentType'),
      originalSizeBytes: _requiredInt(json, 'originalSizeBytes'),
      sha256Hash: _optionalString(_value(json, 'sha256Hash')),
      width: _optionalInt(_value(json, 'width')),
      height: _optionalInt(_value(json, 'height')),
      durationMilliseconds: _optionalInt(_value(json, 'durationMilliseconds')),
      failureCode: _optionalString(_value(json, 'failureCode')),
      failureMessage: _optionalString(_value(json, 'failureMessage')),
      createdAt: _requiredDateTime(json, 'createdAt'),
      originalContentUrl: _resolveOptionalUrl(
        _optionalString(_value(json, 'originalContentUrl')),
        resolveUrl,
      ),
      variants: (rawVariants as List? ?? const [])
          .map(
            (item) => MebablMediaVariant.fromJson(
              _asMap(item),
              resolveUrl: resolveUrl,
            ),
          )
          .toList(growable: false),
    );
  }
}

class MebablMediaVariant {
  final MebablMediaVariantKind kind;
  final String contentType;
  final String extension;
  final int sizeBytes;
  final int? width;
  final int? height;
  final int? bitrateKbps;

  /// Absolute, validated API content route when parsed by MebablStorageService.
  /// Use createDeliveryLink for protected content before fetching this route.
  final String contentUrl;

  const MebablMediaVariant({
    required this.kind,
    required this.contentType,
    required this.extension,
    required this.sizeBytes,
    required this.contentUrl,
    this.width,
    this.height,
    this.bitrateKbps,
  });

  factory MebablMediaVariant.fromJson(
    Map<String, dynamic> json, {
    String Function(String value)? resolveUrl,
  }) {
    final rawUrl = _requiredString(json, 'contentUrl');
    return MebablMediaVariant(
      kind: MebablMediaVariantKind.fromJson(_value(json, 'kind')),
      contentType: _requiredString(json, 'contentType'),
      extension: _requiredString(json, 'extension'),
      sizeBytes: _requiredInt(json, 'sizeBytes'),
      width: _optionalInt(_value(json, 'width')),
      height: _optionalInt(_value(json, 'height')),
      bitrateKbps: _optionalInt(_value(json, 'bitrateKbps')),
      contentUrl: resolveUrl == null ? rawUrl : resolveUrl(rawUrl),
    );
  }
}

Object? _value(Map<String, dynamic> json, String key) =>
    json[key] ?? json[_pascalCase(key)];
String _pascalCase(String value) =>
    value.isEmpty ? value : '${value[0].toUpperCase()}${value.substring(1)}';

String _requiredString(Map<String, dynamic> json, String key) {
  final value = _value(json, key);
  if (value is String && value.trim().isNotEmpty) return value;
  throw FormatException(
    'The media response field "$key" is missing or invalid.',
  );
}

int _requiredInt(Map<String, dynamic> json, String key) {
  final value = _value(json, key);
  if (value is int) return value;
  if (value is num) return value.toInt();
  throw FormatException(
    'The media response field "$key" is missing or invalid.',
  );
}

int? _optionalInt(Object? value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  return null;
}

String? _optionalString(Object? value) => value is String ? value : null;

String? _resolveOptionalUrl(
  String? value,
  String Function(String value)? resolveUrl,
) {
  if (value == null || resolveUrl == null) return value;
  return resolveUrl(value);
}

DateTime _requiredDateTime(Map<String, dynamic> json, String key) {
  final value = _value(json, key);
  if (value is String) {
    final parsed = DateTime.tryParse(value);
    if (parsed != null) return parsed.toUtc();
  }
  throw FormatException(
    'The media response field "$key" is missing or invalid.',
  );
}

Map<String, dynamic> _asMap(Object? value) {
  if (value is Map<String, dynamic>) return value;
  if (value is Map) return Map<String, dynamic>.from(value);
  throw const FormatException('A media variant item is invalid.');
}
