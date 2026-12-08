import 'social_story.dart';

class SocialStoryGroup {
  const SocialStoryGroup({
    required this.ownerUserId,
    required this.username,
    required this.displayName,
    required this.avatarUrl,
    required this.isMine,
    required this.hasUnseenStories,
    required this.latestStoryAtUtc,
    required this.stories,
  });

  final String ownerUserId;
  final String username;
  final String? displayName;
  final String? avatarUrl;
  final bool isMine;
  final bool hasUnseenStories;
  final DateTime latestStoryAtUtc;
  final List<SocialStory> stories;

  factory SocialStoryGroup.fromJson(Map<String, dynamic> json) {
    final storiesJson = json['stories'];
    if (storiesJson is! List) {
      throw const FormatException('Story group field "stories" is invalid.');
    }
    return SocialStoryGroup(
      ownerUserId: _required(json, 'userId'),
      username: _string(json['username']) ?? 'babilo_user',
      displayName: _string(json['displayName']),
      avatarUrl: _string(json['avatarUrl']),
      isMine: json['isMine'] == true,
      hasUnseenStories: json['hasUnseenStories'] == true,
      latestStoryAtUtc: _date(json['latestStoryAtUtc']),
      stories: storiesJson
          .whereType<Map>()
          .map((item) => SocialStory.fromJson(Map<String, dynamic>.from(item)))
          .where((story) => !story.isExpired)
          .toList(growable: false),
    );
  }
}

String _required(Map<String, dynamic> json, String key) {
  final value = _string(json[key]);
  if (value == null) throw FormatException('Story group field "$key" is missing.');
  return value;
}

String? _string(Object? value) => value is String && value.trim().isNotEmpty ? value.trim() : null;

DateTime _date(Object? value) {
  final parsed = DateTime.tryParse(value?.toString() ?? '');
  if (parsed == null) throw const FormatException('Story group timestamp is invalid.');
  return parsed.toUtc();
}
