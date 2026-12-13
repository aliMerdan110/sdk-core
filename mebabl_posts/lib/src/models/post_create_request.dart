import 'post_visibility.dart';

/// Request body for creating a post with Project Media assets.
///
/// File-storage identifiers are intentionally not accepted as post
/// attachments. Images, video, and audio used as post content must be managed
/// as MediaAssets so the platform has one authorization and delivery model.
class MebablPostCreateRequest {
  final String? text;
  final List<String> mediaAssetIds;
  final String visibility;

  MebablPostCreateRequest({
    required this.text,
    Iterable<String> mediaAssetIds = const [],
    String visibility = 'Public',
  }) : visibility = MebablPostVisibility.validate(visibility),
       mediaAssetIds = List.unmodifiable(_normalizeIds(mediaAssetIds));

  Map<String, dynamic> toJson() => {
    'text': text,
    'visibility': visibility,
    if (mediaAssetIds.isNotEmpty) 'mediaAssetIds': mediaAssetIds,
  };
}

List<String> _normalizeIds(Iterable<String> values) {
  final normalized = <String>[];
  final seen = <String>{};

  for (final value in values) {
    final id = value.trim();
    if (!_guidPattern.hasMatch(id) ||
        id.toLowerCase() == '00000000-0000-0000-0000-000000000000') {
      throw ArgumentError.value(
        value,
        'mediaAssetIds',
        'Media asset IDs must be valid GUIDs.',
      );
    }
    if (seen.add(id.toLowerCase())) normalized.add(id);
  }

  return normalized;
}

final RegExp _guidPattern = RegExp(
  r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-'
  r'[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
);
