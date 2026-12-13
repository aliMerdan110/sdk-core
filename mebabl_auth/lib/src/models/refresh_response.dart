/// Token response for an Account session in the configured Application.
///
/// [accountId] is canonical across the Project. [applicationUserId] is the
/// Application-specific user projection returned by the current API.
class MebablRefreshResponse {
  final String accountId;
  final String applicationUserId;
  final String accessToken;
  final String refreshToken;

  const MebablRefreshResponse({
    required this.accountId,
    String? applicationUserId,
    @Deprecated('Use applicationUserId; accountId is the canonical identity.')
    String? userId,
    required this.accessToken,
    required this.refreshToken,
  }) : applicationUserId = applicationUserId ?? userId ?? '';

  /// Legacy name for [applicationUserId].
  @Deprecated('Use applicationUserId; use accountId for Project identity.')
  String get userId => applicationUserId;

  factory MebablRefreshResponse.fromJson(Map<String, dynamic> json) {
    final applicationUserId = _optionalString(json, 'applicationUserId') ??
        _requiredString(json, 'userId');
    return MebablRefreshResponse(
      accountId: _requiredString(json, 'accountId'),
      applicationUserId: applicationUserId,
      accessToken: _requiredString(json, 'accessToken'),
      refreshToken: _requiredString(json, 'refreshToken'),
    );
  }
}

String? _optionalString(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value == null) return null;
  if (value is! String || value.trim().isEmpty) return null;
  return value.trim();
}

String _requiredString(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value is! String || value.trim().isEmpty) {
    throw FormatException('Refresh response is missing "$key".');
  }
  return value.trim();
}
