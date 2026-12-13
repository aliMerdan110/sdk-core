import 'package:flutter_test/flutter_test.dart';
import 'package:mebabl_auth/mebabl_auth.dart';

void main() {
  group('MebablLoginResponse', () {
    test('parses the backend login response', () {
      final result = MebablLoginResponse.fromJson({
        'accountId': 'account-1',
        'applicationUserId': 'application-user-1',
        'accessToken': 'access-token',
        'refreshToken': 'refresh-token',
      });

      expect(result.accountId, 'account-1');
      expect(result.applicationUserId, 'application-user-1');
      // ignore: deprecated_member_use_from_same_package
      expect(result.userId, 'application-user-1');
      expect(result.accessToken, 'access-token');
      expect(result.refreshToken, 'refresh-token');
    });

    test('rejects a response missing a required token', () {
      expect(
        () => MebablLoginResponse.fromJson({
          'accountId': 'account-1',
          'applicationUserId': 'application-user-1',
          'accessToken': 'access-token',
        }),
        throwsFormatException,
      );
    });
  });

  test('accepts legacy userId only as an Application projection alias', () {
    final result = MebablLoginResponse.fromJson({
      'accountId': 'account-1',
      'userId': 'legacy-projection-1',
      'accessToken': 'access-token',
      'refreshToken': 'refresh-token',
    });

    expect(result.accountId, 'account-1');
    expect(result.applicationUserId, 'legacy-projection-1');
  });

  test('register response uses the same token contract as login', () {
    final result = MebablRegisterResponse.fromJson({
      'accountId': 'account-1',
      'applicationUserId': 'application-user-1',
      'accessToken': 'access-token',
      'refreshToken': 'refresh-token',
    });

    expect(result.applicationUserId, 'application-user-1');
    expect(result.refreshToken, 'refresh-token');
  });

  test('parses the complete backend refresh response', () {
    final result = MebablRefreshResponse.fromJson({
      'accountId': 'account-1',
      'applicationUserId': 'application-user-1',
      'accessToken': 'new-access',
      'refreshToken': 'new-refresh',
    });

    expect(result.accountId, 'account-1');
    expect(result.applicationUserId, 'application-user-1');
    expect(result.accessToken, 'new-access');
    expect(result.refreshToken, 'new-refresh');
  });

  test('serializes registration request using backend field names', () {
    const request = MebablRegisterRequest(
      email: ' user@example.com ',
      username: ' user ',
      password: 'secret',
    );

    expect(request.toJson(), {
      'email': 'user@example.com',
      'username': 'user',
      'password': 'secret',
    });
  });

  test('parses current user and defaults absent role lists', () {
    final user = AuthUser.fromJson(
      {
        'accountId': 'account-1',
        'applicationUserId': 'application-user-1',
        'email': 'user@example.com',
        'username': 'user',
        'emailVerified': true,
      },
      fallbackApplicationId: 'application-1',
    );

    expect(user.applicationId, 'application-1');
    expect(user.applicationUserId, 'application-user-1');
    expect(user.roles, isEmpty);
    expect(user.permissions, isEmpty);
    expect(user.emailVerified, isTrue);
    expect(user.hasRole('Owner'), isFalse);
  });

  test('rejects a current-user response without canonical Account identity', () {
    expect(
      () => AuthUser.fromJson({
        'applicationUserId': 'projection-1',
        'applicationId': 'application-1',
      }),
      throwsFormatException,
    );
  });

  test('rejects a current-user response without its Application projection', () {
    expect(
      () => AuthUser.fromJson({
        'accountId': 'account-1',
        'applicationId': 'application-1',
      }),
      throwsFormatException,
    );
  });

  test('parses roles and permissions without empty entries', () {
    final user = AuthUser.fromJson({
      'accountId': 'account-1',
      'applicationUserId': 'application-user-1',
      'applicationId': 'application-1',
      'roles': ['Owner', '', null, 'Admin'],
      'permissions': ['live.view', '  ', 'live.publish'],
    });

    expect(user.roles, ['Owner', 'Admin']);
    expect(user.permissions, ['live.view', 'live.publish']);
    expect(user.hasPermission('live.publish'), isTrue);
  });

  test('accepts applicationUserId as the explicit projection field', () {
    final result = MebablLoginResponse.fromJson({
      'accountId': 'account-1',
      'applicationUserId': 'projection-1',
      'accessToken': 'access-token',
      'refreshToken': 'refresh-token',
    });

    expect(result.accountId, 'account-1');
    expect(result.applicationUserId, 'projection-1');
  });

  test('AuthUser exposes Account identity separately from application projection', () {
    final user = AuthUser.fromJson({
      'accountId': 'account-1',
      'applicationUserId': 'projection-1',
      'applicationId': 'application-1',
      'email': 'user@example.com',
      'username': 'same-handle-is-not-the-identity',
    });

    expect(user.accountId, 'account-1');
    expect(user.applicationUserId, 'projection-1');
  });
}
