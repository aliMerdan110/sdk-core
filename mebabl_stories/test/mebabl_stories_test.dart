import 'package:flutter_test/flutter_test.dart';
import 'package:mebabl_stories/mebabl_stories.dart';

void main() {
  group('SocialStory', () {
    test('parses an image story correctly', () {
      final now = DateTime.now().toUtc();

      final story = SocialStory.fromJson(
        _storyJson(expiresAtUtc: now.add(const Duration(hours: 23))),
      );

      expect(story.id, 'story-1');
      expect(story.ownerUserId, 'user-1');
      expect(story.username, 'alice');
      expect(story.mediaKind, 'Image');
      expect(story.isVideo, isFalse);
      expect(story.isExpired, isFalse);
      expect(story.viewCount, 5);
      expect(story.reactionCount, 2);
      expect(story.createdAtUtc.isUtc, isTrue);
    });

    test('detects video stories', () {
      final story = SocialStory.fromJson(
        _storyJson(
          mediaKind: 'Video',
          contentType: 'video/mp4',
          expiresAtUtc: DateTime.now().toUtc().add(const Duration(hours: 1)),
        ),
      );

      expect(story.isVideo, isTrue);
    });

    test('throws FormatException when a required field is missing', () {
      final json = _storyJson(
        expiresAtUtc: DateTime.now().toUtc().add(const Duration(hours: 1)),
      );

      json.remove('mediaAssetId');

      expect(() => SocialStory.fromJson(json), throwsFormatException);
    });
  });

  group('SocialStoryGroup', () {
    test('parses group and filters expired stories', () {
      final now = DateTime.now().toUtc();

      final group = SocialStoryGroup.fromJson({
        'userId': 'user-1',
        'username': 'alice',
        'displayName': 'Alice',
        'isMine': false,
        'hasUnseenStories': true,
        'latestStoryAtUtc': now.toIso8601String(),
        'stories': [
          _storyJson(
            id: 'active-story',
            expiresAtUtc: now.add(const Duration(hours: 1)),
          ),
          _storyJson(
            id: 'expired-story',
            expiresAtUtc: now.subtract(const Duration(minutes: 1)),
          ),
        ],
      });

      expect(group.ownerUserId, 'user-1');
      expect(group.username, 'alice');
      expect(group.hasUnseenStories, isTrue);
      expect(group.stories.length, 1);
      expect(group.stories.first.id, 'active-story');
    });

    test('throws FormatException when stories is not a list', () {
      expect(
        () => SocialStoryGroup.fromJson({
          'userId': 'user-1',
          'latestStoryAtUtc': DateTime.now().toUtc().toIso8601String(),
          'stories': 'invalid',
        }),
        throwsFormatException,
      );
    });
  });

  group('SocialStoryViewer', () {
    test('parses viewer information correctly', () {
      final viewer = SocialStoryViewer.fromJson({
        'userId': 'viewer-1',
        'username': 'bob',
        'displayName': 'Bob',
        'avatarUrl': 'https://example.com/avatar.jpg',
        'viewedAtUtc': DateTime.now().toUtc().toIso8601String(),
      });

      expect(viewer.userId, 'viewer-1');
      expect(viewer.username, 'bob');
      expect(viewer.displayName, 'Bob');
      expect(viewer.avatarUrl, 'https://example.com/avatar.jpg');
      expect(viewer.viewedAtUtc.isUtc, isTrue);
    });

    test('throws FormatException when viewer identity is missing', () {
      expect(
        () => SocialStoryViewer.fromJson({
          'viewedAtUtc': DateTime.now().toUtc().toIso8601String(),
        }),
        throwsFormatException,
      );
    });
  });
}

Map<String, dynamic> _storyJson({
  String id = 'story-1',
  String mediaKind = 'Image',
  String contentType = 'image/jpeg',
  required DateTime expiresAtUtc,
}) {
  final now = DateTime.now().toUtc();

  return {
    'id': id,
    'ownerUserId': 'user-1',
    'username': 'alice',
    'displayName': 'Alice',
    'avatarUrl': 'https://example.com/avatar.jpg',
    'mediaAssetId': 'asset-1',
    'mediaKind': mediaKind,
    'mediaContentType': contentType,
    'mediaWidth': 1080,
    'mediaHeight': 1920,
    'mediaDurationMilliseconds': null,
    'caption': 'Test story',
    'audience': 'Followers',
    'createdAtUtc': now.subtract(const Duration(minutes: 1)).toIso8601String(),
    'expiresAtUtc': expiresAtUtc.toIso8601String(),
    'viewCount': 5,
    'reactionCount': 2,
    'isViewedByMe': false,
    'myReaction': null,
    'isMine': true,
  };
}
