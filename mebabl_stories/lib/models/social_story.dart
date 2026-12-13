class SocialStory {
  const SocialStory({
    required this.id,
    required this.ownerAccountId,
    required this.username,
    required this.displayName,
    required this.avatarUrl,
    required this.mediaAssetId,
    required this.mediaKind,
    required this.contentType,
    required this.width,
    required this.height,
    required this.durationMilliseconds,
    required this.caption,
    required this.audience,
    required this.createdAtUtc,
    required this.expiresAtUtc,
    required this.viewCount,
    required this.reactionCount,
    required this.isViewedByMe,
    required this.myReaction,
    required this.isMine,
  });

  final String id;
  final String ownerAccountId;
  final String username;
  final String? displayName;
  final String? avatarUrl;
  final String mediaAssetId;
  final String mediaKind;
  final String contentType;
  final int? width;
  final int? height;
  final int? durationMilliseconds;
  final String? caption;
  final String audience;
  final DateTime createdAtUtc;
  final DateTime expiresAtUtc;
  final int viewCount;
  final int reactionCount;
  final bool isViewedByMe;
  final String? myReaction;
  final bool isMine;

  bool get isVideo =>
      mediaKind.toLowerCase() == 'video' || contentType.toLowerCase().startsWith('video/');
  bool get isExpired => !expiresAtUtc.isAfter(DateTime.now().toUtc());

  factory SocialStory.fromJson(Map<String, dynamic> json) {
    return SocialStory(
      id: _requiredString(json, 'id'),
      ownerAccountId: _requiredString(json, 'ownerAccountId'),
      username: _string(json['username']) ?? 'babilo_user',
      displayName: _string(json['displayName']),
      avatarUrl: _string(json['avatarUrl']),
      mediaAssetId: _requiredString(json, 'mediaAssetId'),
      mediaKind: _string(json['mediaKind']) ?? 'Image',
      contentType: _string(json['mediaContentType']) ?? 'application/octet-stream',
      width: _int(json['mediaWidth']),
      height: _int(json['mediaHeight']),
      durationMilliseconds: _int(json['mediaDurationMilliseconds']),
      caption: _string(json['caption']),
      audience: _string(json['audience']) ?? 'Followers',
      createdAtUtc: _date(json['createdAtUtc'], 'createdAtUtc'),
      expiresAtUtc: _date(json['expiresAtUtc'], 'expiresAtUtc'),
      viewCount: _int(json['viewCount']) ?? 0,
      reactionCount: _int(json['reactionCount']) ?? 0,
      isViewedByMe: json['isViewedByMe'] == true,
      myReaction: _string(json['myReaction']),
      isMine: json['isMine'] == true,
    );
  }
}

String _requiredString(Map<String, dynamic> json, String key) {
  final value = _string(json[key]);
  if (value == null || value.isEmpty) {
    throw FormatException('Story response field "$key" is missing.');
  }
  return value;
}

String? _string(Object? value) {
  if (value is String && value.trim().isNotEmpty) {
    return value.trim();
  }
  return null;
}

int? _int(Object? value) {
  if (value is int) {
    return value;
  }
  if (value is num) {
    return value.toInt();
  }
  return int.tryParse(value?.toString() ?? '');
}

DateTime _date(Object? value, String key) {
  final parsed = DateTime.tryParse(value?.toString() ?? '');
  if (parsed == null) {
    throw FormatException('Story response field "$key" is invalid.');
  }
  return parsed.toUtc();
}
