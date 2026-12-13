import 'media_asset.dart';

/// One page from the authenticated Project media library.
class MebablMediaAssetPage {
  final int page;
  final int pageSize;
  final int totalCount;
  final int totalPages;
  final List<MebablMediaAsset> items;

  const MebablMediaAssetPage({
    required this.page,
    required this.pageSize,
    required this.totalCount,
    required this.totalPages,
    required this.items,
  });

  factory MebablMediaAssetPage.fromJson(
    Map<String, dynamic> json, {
    String Function(String value)? resolveUrl,
  }) {
    final rawItems = json['items'] ?? json['Items'];
    if (rawItems is! List) {
      throw const FormatException(
        'The media library items collection is invalid.',
      );
    }
    final page = _requiredInt(json, 'page');
    final pageSize = _requiredInt(json, 'pageSize');
    final totalCount = _requiredInt(json, 'totalCount');
    if (pageSize <= 0) {
      throw const FormatException(
        'The media page size must be greater than zero.',
      );
    }
    final totalPages =
        _optionalInt(json['totalPages'] ?? json['TotalPages']) ??
        (totalCount == 0 ? 0 : (totalCount / pageSize).ceil());

    return MebablMediaAssetPage(
      page: page,
      pageSize: pageSize,
      totalCount: totalCount,
      totalPages: totalPages,
      items: rawItems
          .map(
            (item) =>
                MebablMediaAsset.fromJson(_asMap(item), resolveUrl: resolveUrl),
          )
          .toList(growable: false),
    );
  }
}

int _requiredInt(Map<String, dynamic> json, String key) {
  final value = json[key] ?? json[_pascalCase(key)];
  if (value is int) return value;
  if (value is num) return value.toInt();
  throw FormatException('The media page field "$key" is missing or invalid.');
}

int? _optionalInt(Object? value) => value is num ? value.toInt() : null;
String _pascalCase(String value) =>
    value.isEmpty ? value : '${value[0].toUpperCase()}${value.substring(1)}';

Map<String, dynamic> _asMap(Object? value) {
  if (value is Map<String, dynamic>) return value;
  if (value is Map) return Map<String, dynamic>.from(value);
  throw const FormatException('A media library item is invalid.');
}
