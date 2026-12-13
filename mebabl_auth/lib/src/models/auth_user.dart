/// The signed-in Project Account as seen through the current Application.
///
/// [accountId] is the canonical identity across Applications in a Project.
/// [applicationUserId] identifies this Account's Application-specific
/// projection. A legacy compatibility getter is retained for older callers.
class AuthUser {
  final String accountId;
  final String applicationUserId;
  final String applicationId;
  final String email;
  final String username;
  final bool emailVerified;
  final List<String> roles;
  final List<String> permissions;

  const AuthUser({
    required this.accountId,
    String? applicationUserId,
    @Deprecated('Use applicationUserId; accountId is the canonical identity.')
    String? userId,
    required this.applicationId,
    required this.email,
    required this.username,
    this.emailVerified = false,
    required this.roles,
    required this.permissions,
  }) : applicationUserId = applicationUserId ?? userId ?? '';

  /// Legacy name for [applicationUserId]. It is not the canonical Account ID.
  @Deprecated('Use applicationUserId; use accountId for Project identity.')
  String get userId => applicationUserId;

  factory AuthUser.fromJson(
    Map<String, dynamic> json, {
    String? fallbackApplicationId,
  }) {
    final accountId = _readString(json, 'accountId');
    final applicationUserId = _readString(json, 'applicationUserId').isNotEmpty
        ? _readString(json, 'applicationUserId')
        : _readString(json, 'userId');
    final responseApplicationId = _readString(json, 'applicationId');
    final applicationId = responseApplicationId.isNotEmpty
        ? responseApplicationId
        : (fallbackApplicationId ?? '');

    if (accountId.isEmpty) {
      throw const FormatException(
        'Current-user response is missing the canonical accountId.',
      );
    }
    if (applicationUserId.isEmpty) {
      throw const FormatException(
        'Current-user response is missing applicationUserId.',
      );
    }
    if (applicationId.isEmpty) {
      throw const FormatException(
        'Current-user response is missing applicationId.',
      );
    }

    return AuthUser(
      accountId: accountId,
      applicationUserId: applicationUserId,
      applicationId: applicationId,
      email: _readString(json, 'email'),
      username: _readString(json, 'username'),
      emailVerified: json['emailVerified'] == true,
      roles: _readStringList(json['roles']),
      permissions: _readStringList(json['permissions']),
    );
  }

  static String _readString(Map<String, dynamic> json, String key) {
    final value = json[key];
    return value is String ? value : (value?.toString() ?? '');
  }

  static List<String> _readStringList(dynamic value) {
    if (value is! List) return const [];

    return value
        .where((item) => item != null)
        .map((item) => item.toString().trim())
        .where((item) => item.isNotEmpty)
        .toList(growable: false);
  }

  bool hasRole(String role) => roles.contains(role);

  bool hasPermission(String permission) => permissions.contains(permission);

  @override
  String toString() {
    return 'AuthUser('
        'accountId: $accountId, '
        'applicationUserId: $applicationUserId, '
        'applicationId: $applicationId, '
        'email: $email, '
        'username: $username, '
        'emailVerified: $emailVerified, '
        'roles: $roles, '
        'permissions: $permissions'
        ')';
  }
}
