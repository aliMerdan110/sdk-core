class SocialStoryViewer {
  const SocialStoryViewer({
    required this.accountId,
    required this.username,
    required this.displayName,
    required this.avatarUrl,
    required this.viewedAtUtc,
  });

  final String accountId;
  final String username;
  final String? displayName;
  final String? avatarUrl;
  final DateTime viewedAtUtc;

  factory SocialStoryViewer.fromJson(Map<String, dynamic> json) {
    final date = DateTime.tryParse(json['viewedAtUtc']?.toString() ?? '');
    final accountId = json['accountId']?.toString().trim();
    final username = json['username']?.toString().trim();
    if (date == null ||
        accountId == null ||
        accountId.isEmpty ||
        username == null ||
        username.isEmpty) {
      throw const FormatException('Story viewer Account identity or timestamp is invalid.');
    }
    return SocialStoryViewer(
      accountId: accountId,
      username: username,
      displayName: _optionalString(json['displayName']),
      avatarUrl: _optionalString(json['avatarUrl']),
      viewedAtUtc: date.toUtc(),
    );
  }
}


String? _optionalString(Object? value) {
  if (value is String && value.trim().isNotEmpty) return value.trim();
  return null;
}
