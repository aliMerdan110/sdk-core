import 'social_story_group.dart';
import 'social_story_viewer.dart';

class SocialStoryFeedPage {
  const SocialStoryFeedPage({
    required this.items,
    required this.hasMore,
    required this.nextCursor,
  });

  final List<SocialStoryGroup> items;
  final bool hasMore;
  final String? nextCursor;

  factory SocialStoryFeedPage.fromJson(Map<String, dynamic> json) {
    final rawItems = json['items'];
    if (rawItems is! List) {
      throw const FormatException('Story feed page items are invalid.');
    }
    final hasMore = json['hasMore'] == true;
    final nextCursor = _optionalString(json['nextCursor']);
    if (hasMore && nextCursor == null) {
      throw const FormatException('Story feed page is missing its continuation cursor.');
    }
    return SocialStoryFeedPage(
      items: rawItems
          .map((item) {
            if (item is! Map) {
              throw const FormatException(
                'Story feed page contains an invalid group entry.',
              );
            }
            return SocialStoryGroup.fromJson(Map<String, dynamic>.from(item));
          })
          .where((group) => group.stories.isNotEmpty)
          .toList(growable: false),
      hasMore: hasMore,
      nextCursor: nextCursor,
    );
  }
}

class SocialStoryViewerPage {
  const SocialStoryViewerPage({
    required this.items,
    required this.hasMore,
    required this.nextCursor,
  });

  final List<SocialStoryViewer> items;
  final bool hasMore;
  final String? nextCursor;

  factory SocialStoryViewerPage.fromJson(Map<String, dynamic> json) {
    final rawItems = json['items'];
    if (rawItems is! List) {
      throw const FormatException('Story viewer page items are invalid.');
    }
    final hasMore = json['hasMore'] == true;
    final nextCursor = _optionalString(json['nextCursor']);
    if (hasMore && nextCursor == null) {
      throw const FormatException('Story viewer page is missing its continuation cursor.');
    }
    return SocialStoryViewerPage(
      items: rawItems
          .map((item) {
            if (item is! Map) {
              throw const FormatException(
                'Story viewer page contains an invalid viewer entry.',
              );
            }
            return SocialStoryViewer.fromJson(Map<String, dynamic>.from(item));
          })
          .toList(growable: false),
      hasMore: hasMore,
      nextCursor: nextCursor,
    );
  }
}

String? _optionalString(Object? value) =>
    value is String && value.trim().isNotEmpty ? value.trim() : null;
