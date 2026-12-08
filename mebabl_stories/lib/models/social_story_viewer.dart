class SocialStoryViewer {
  const SocialStoryViewer({
    required this.userId,
    required this.username,
    required this.displayName,
    required this.avatarUrl,
    required this.viewedAtUtc,
  });

  final String userId;
  final String username;
  final String? displayName;
  final String? avatarUrl;
  final DateTime viewedAtUtc;

  factory SocialStoryViewer.fromJson(Map<String, dynamic> json) {
    final date = DateTime.tryParse(json['viewedAtUtc']?.toString() ?? '');
    if (date == null) throw const FormatException('Viewer timestamp is invalid.');
    final userId = json['userId']?.toString();
    final username = json['username']?.toString();
    if (userId == null || username == null) {
      throw const FormatException('Story viewer identity is invalid.');
    }
    return SocialStoryViewer(
      userId: userId,
      username: username,
      displayName: json['displayName']?.toString(),
      avatarUrl: json['avatarUrl']?.toString(),
      viewedAtUtc: date.toUtc(),
    );
  }
}
