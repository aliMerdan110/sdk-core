import 'dart:async';
import 'dart:convert';

import 'package:mebabl_core/mebabl_core.dart';

import '../models/auth_state.dart';
import '../models/auth_user.dart';
import '../models/login_response.dart';
import '../models/refresh_response.dart';
import '../models/register_request.dart';
import '../models/register_response.dart';
import '../models/session_manager.dart';

/// Project Account authentication in the configured client Application.
///
/// [AuthUser.accountId] is the stable Project identity;
/// [AuthUser.applicationUserId] is the current Application projection.
/// Application authentication is handled by [MebablCore].
class MebablAuthService implements MebablAuthProvider {
  static const String registerEndpoint = '/api/sdk/auth/register';
  static const String loginEndpoint = '/api/sdk/auth/login';
  static const String refreshEndpoint = '/api/sdk/auth/refresh';
  static const String logoutEndpoint = '/api/sdk/auth/logout';
  static const String meEndpoint = '/api/sdk/auth/me';
  static const String changePasswordEndpoint = '/api/sdk/auth/change-password';
  static const String forgotPasswordEndpoint = '/api/sdk/auth/forgot-password';
  static const String resetPasswordEndpoint = '/api/sdk/auth/reset-password';
  static const String verifyEmailEndpoint = '/api/sdk/auth/verify-email';
  static const String resendVerificationEmailEndpoint =
      '/api/sdk/auth/resend-verification-email';

  final MebablCore core;
  final Duration clockSkew;

  late final MebablSessionManager session;
  Future<MebablRefreshResponse>? _refreshFuture;
  MebablRefreshResponse? _lastRefreshResponse;
  int _sessionGeneration = 0;
  Future<void> _storageMutationQueue = Future<void>.value();

  MebablAuthService({
    required this.core,
    this.clockSkew = const Duration(seconds: 30),
  }) {
    session = MebablSessionManager(auth: this);
    core.addAuthProvider(this);
  }

  AuthUser? get currentUser => session.currentUser;

  Stream<AuthUser?> get authStateChanges => session.authStateChanges;

  Stream<MebablAuthStateChanged> get authStateEvents => session.authStateEvents;

  /// Monotonic identity for the locally active session.
  ///
  /// Session hydration uses this value to ignore responses started by an
  /// earlier login or logout operation.
  int get sessionGeneration => _sessionGeneration;

  Future<void> initialize() => session.initialize();

  Future<AuthUser?> reload() => session.reload();

  /// Registers a user. Backend registration creates the user session and
  /// returns both tokens; a separate login request is not required.
  Future<MebablRegisterResponse> register({
    required String email,
    required String username,
    required String password,
  }) async {
    final request = MebablRegisterRequest(
      email: email,
      username: username,
      password: password,
    );

    final response = await core.http.post<Map<String, dynamic>>(
      registerEndpoint,
      data: request.toJson(),
      authMode: MebablAuthMode.application,
    );

    final result = _parseLoginResponse(
      response.data,
      'Invalid register response.',
    );

    final sessionGeneration = await _storeSession(result);
    if (sessionGeneration != _sessionGeneration) {
      throw _sessionChangedDuringRefresh();
    }
    session.signedIn(
      AuthUser(
        accountId: result.accountId,
        applicationUserId: result.applicationUserId,
        applicationId: core.config.applicationId,
        email: email.trim(),
        username: username.trim(),
        roles: const [],
        permissions: const [],
      ),
    );
    await _tryLoadCurrentUser(expectedGeneration: sessionGeneration);
    return result;
  }

  /// Signs in with either the Project email address or the username reserved
  /// inside the configured Application. Exactly one identifier may be supplied.
  /// The [email] argument remains available for source compatibility.
  Future<MebablLoginResponse> login({
    String? email,
    String? username,
    String? identifier,
    required String password,
  }) async {
    final suppliedIdentifiers = [identifier, email, username]
        .map((value) => value?.trim() ?? '')
        .where((value) => value.isNotEmpty)
        .toList(growable: false);

    if (suppliedIdentifiers.length != 1) {
      throw ArgumentError(
        'Provide exactly one of identifier, email, or username.',
      );
    }

    final signInIdentifier = suppliedIdentifiers.single;
    final isEmail = signInIdentifier.contains('@');

    final response = await core.http.post<Map<String, dynamic>>(
      loginEndpoint,
      data: {
        'identifier': signInIdentifier,
        'password': password,
      },
      authMode: MebablAuthMode.application,
    );

    final result = _parseLoginResponse(
      response.data,
      'Invalid login response.',
    );

    final sessionGeneration = await _storeSession(result);
    if (sessionGeneration != _sessionGeneration) {
      throw _sessionChangedDuringRefresh();
    }
    session.signedIn(
      AuthUser(
        accountId: result.accountId,
        applicationUserId: result.applicationUserId,
        applicationId: core.config.applicationId,
        email: isEmail ? signInIdentifier : '',
        username: isEmail ? '' : signInIdentifier,
        roles: const [],
        permissions: const [],
      ),
    );
    await _tryLoadCurrentUser(expectedGeneration: sessionGeneration);
    return result;
  }

  /// Forces a refresh-token rotation and stores the returned token pair.
  /// Concurrent refresh calls share the same in-flight rotation.
  Future<MebablRefreshResponse> refresh() async {
    final existing = _refreshFuture;
    if (existing != null) return existing;

    final observedAccessToken = await core.tokenStorage.getAccessToken();
    final refreshStartedWhileReading = _refreshFuture;
    if (refreshStartedWhileReading != null) {
      return refreshStartedWhileReading;
    }

    final latestAccessToken = await core.tokenStorage.getAccessToken();
    final lastRefresh = _lastRefreshResponse;
    if (lastRefresh != null &&
        latestAccessToken != null &&
        latestAccessToken != observedAccessToken &&
        latestAccessToken == lastRefresh.accessToken) {
      return lastRefresh;
    }

    return _refreshOnce(
      observedAccessToken: observedAccessToken,
      force: true,
    );
  }

  Future<String?> getAccessToken() => core.tokenStorage.getAccessToken();

  /// Returns a non-expired Account-session JWT, rotating the refresh token when needed.
  /// Returns null when there is no locally stored user session.
  @override
  Future<String?> getValidAccessToken() async {
    final accessToken = await core.tokenStorage.getAccessToken();
    final refreshToken = await core.tokenStorage.getRefreshToken();

    if ((accessToken == null || accessToken.isEmpty) &&
        (refreshToken == null || refreshToken.isEmpty)) {
      return null;
    }

    if (accessToken != null &&
        accessToken.isNotEmpty &&
        !_isTokenExpired(accessToken)) {
      return accessToken;
    }

    if (refreshToken == null || refreshToken.isEmpty) {
      await clearLocalSession();
      return null;
    }

    return _refreshAccessTokenOnce(observedAccessToken: accessToken);
  }

  Future<String> _refreshAccessTokenOnce({
    String? observedAccessToken,
  }) async {
    final result = await _refreshOnce(
      observedAccessToken: observedAccessToken,
    );
    return result.accessToken;
  }

  Future<MebablRefreshResponse> _refreshOnce({
    String? observedAccessToken,
    bool force = false,
  }) {
    final existing = _refreshFuture;
    if (existing != null) return existing;

    final future = _refreshWithRecheck(
      observedAccessToken: observedAccessToken,
      force: force,
    );
    _refreshFuture = future;

    return future.whenComplete(() {
      if (identical(_refreshFuture, future)) {
        _refreshFuture = null;
      }
    });
  }

  Future<MebablRefreshResponse> _refreshWithRecheck({
    required String? observedAccessToken,
    required bool force,
  }) async {
    // A parallel request may already have rotated and stored a newer pair.
    // Reuse that exact response rather than rotating the new refresh token a
    // second time. This cache is process-local and never stores secrets on disk.
    if (!force) {
      final latestAccessToken = await core.tokenStorage.getAccessToken();
      final lastRefresh = _lastRefreshResponse;
      if (lastRefresh != null &&
          latestAccessToken != null &&
          latestAccessToken.isNotEmpty &&
          latestAccessToken != observedAccessToken &&
          latestAccessToken == lastRefresh.accessToken &&
          !_isTokenExpired(latestAccessToken)) {
        return lastRefresh;
      }
    }

    return _requestRefresh();
  }

  Future<MebablRefreshResponse> _requestRefresh() async {
    final generation = _sessionGeneration;
    final refreshToken = await core.tokenStorage.getRefreshToken();

    if (generation != _sessionGeneration) {
      throw _sessionChangedDuringRefresh();
    }

    if (refreshToken == null || refreshToken.isEmpty) {
      await clearLocalSession();
      throw const MebablException(
        message: 'No refresh token is available. Please sign in again.',
        statusCode: 401,
      );
    }

    try {
      final response = await core.http.post<Map<String, dynamic>>(
        refreshEndpoint,
        data: {'refreshToken': refreshToken},
        authMode: MebablAuthMode.none,
      );

      final data = response.data;
      if (data == null) {
        throw const MebablException(
          message: 'The refresh endpoint returned an empty response.',
        );
      }

      final result = MebablRefreshResponse.fromJson(data);
      await _enqueueStorageMutation(() async {
        if (generation != _sessionGeneration) {
          throw _sessionChangedDuringRefresh();
        }
        await core.tokenStorage.saveTokens(
          accessToken: result.accessToken,
          refreshToken: result.refreshToken,
        );
      });

      // A logout, password change, password reset, or newer sign-in may have
      // superseded this network operation while it was in flight. Never return
      // its token to an interceptor after that session transition.
      if (generation != _sessionGeneration) {
        throw _sessionChangedDuringRefresh();
      }

      _lastRefreshResponse = result;
      return result;
    } on MebablException catch (error) {
      // Only reject and clear the session that issued this refresh token.
      // A stale 401 must never erase a newer sign-in that completed meanwhile.
      if (error.isUnauthorized && generation == _sessionGeneration) {
        await clearLocalSession();
      }
      rethrow;
    } on FormatException catch (error) {
      throw MebablException(
        message: 'The refresh endpoint returned an invalid response.',
        cause: error,
      );
    }
  }

  MebablException _sessionChangedDuringRefresh() => const MebablException(
        message: 'The authentication session changed during token refresh. '
            'Retry the request.',
        statusCode: 409,
      );

  Future<void> _enqueueStorageMutation(Future<void> Function() operation) {
    final completer = Completer<void>();
    _storageMutationQueue = _storageMutationQueue.then((_) async {
      try {
        await operation();
        completer.complete();
      } catch (error, stackTrace) {
        completer.completeError(error, stackTrace);
      }
    });
    return completer.future;
  }

  Future<AuthUser> me() async {
    final response = await core.http.get<Map<String, dynamic>>(
      meEndpoint,
      authMode: MebablAuthMode.user,
    );

    final data = response.data;
    if (data == null) {
      throw const MebablException(
        message: 'The current-user endpoint returned an empty response.',
      );
    }

    try {
      return AuthUser.fromJson(
        data,
        fallbackApplicationId: core.config.applicationId,
      );
    } on FormatException catch (error) {
      throw MebablException(
        message: 'The current-user endpoint returned an invalid response.',
        statusCode: 502,
        cause: error,
      );
    }
  }

  Future<bool> isAuthenticated() async {
    final token = await getValidAccessToken();
    return token != null && token.isNotEmpty;
  }

  Future<void> logout() async {
    // Capture the session this logout was requested for. A concurrent sign-in
    // creates a newer generation and must never be revoked or cleared by this
    // older operation.
    final expectedGeneration = _sessionGeneration;

    try {
      // Wait for a rotation already in progress before reading the token pair.
      // Otherwise logout could revoke the old token while a parallel refresh
      // successfully creates a new server session.
      final pendingRefresh = _refreshFuture;
      if (pendingRefresh != null) {
        try {
          await pendingRefresh;
        } on MebablException {
          // Logout still clears the matching local session when refresh cannot
          // complete. The server session will expire if it cannot be revoked.
        }
      }

      if (expectedGeneration != _sessionGeneration) return;

      // Resolve an expired access token first. The logout command must contain
      // the currently active refresh token after any automatic rotation.
      await getValidAccessToken();
      if (expectedGeneration != _sessionGeneration) return;

      final refreshToken = await core.tokenStorage.getRefreshToken();
      if (expectedGeneration != _sessionGeneration) return;

      if (refreshToken != null && refreshToken.isNotEmpty) {
        await core.http.post<void>(
          logoutEndpoint,
          data: {'refreshToken': refreshToken},
          authMode: MebablAuthMode.user,
        );
      }
    } finally {
      await clearLocalSessionIfCurrent(expectedGeneration);
    }
  }

  Future<void> clearLocalSession() async {
    // Increment before awaiting storage so in-flight refresh requests become
    // stale immediately and cannot write tokens back after logout.
    final generation = ++_sessionGeneration;
    _lastRefreshResponse = null;
    await _enqueueStorageMutation(core.tokenStorage.clear);

    // A new sign-in may have completed while secure storage was being cleared.
    // Never publish a stale signed-out state over that newer session.
    if (generation == _sessionGeneration) {
      session.signedOutLocal();
    }
  }

  /// Clears credentials only when [expectedGeneration] is still current.
  ///
  /// This is used by session hydration to prevent a stale 401 response from an
  /// older request from clearing a newer sign-in.
  Future<bool> clearLocalSessionIfCurrent(int expectedGeneration) async {
    if (expectedGeneration != _sessionGeneration) return false;
    await clearLocalSession();
    return _sessionGeneration == expectedGeneration + 1;
  }

  Future<String> forgotPassword({required String email}) async {
    final response = await core.http.post<Map<String, dynamic>>(
      forgotPasswordEndpoint,
      data: {'email': email.trim()},
      authMode: MebablAuthMode.application,
    );
    return _readMessage(
      response.data,
      fallback: 'Password reset instructions have been sent.',
    );
  }

  Future<String> resetPassword({
    required String token,
    required String newPassword,
  }) async {
    final expectedGeneration = _sessionGeneration;
    final response = await core.http.post<Map<String, dynamic>>(
      resetPasswordEndpoint,
      data: {
        'token': token,
        'newPassword': newPassword,
      },
      authMode: MebablAuthMode.none,
    );
    final message = _readMessage(
      response.data,
      fallback: 'Password has been reset successfully.',
    );

    // The backend changes the Account security stamp and revokes all of its
    // Project sessions after a successful password reset.
    await clearLocalSessionIfCurrent(expectedGeneration);
    return message;
  }

  Future<String> verifyEmail({required String token}) async {
    final response = await core.http.post<Map<String, dynamic>>(
      verifyEmailEndpoint,
      data: {'token': token},
      authMode: MebablAuthMode.none,
    );
    return _readMessage(
      response.data,
      fallback: 'Email has been verified successfully.',
    );
  }

  Future<String> resendVerificationEmail() async {
    final response = await core.http.post<Map<String, dynamic>>(
      resendVerificationEmailEndpoint,
      authMode: MebablAuthMode.user,
    );
    return _readMessage(
      response.data,
      fallback: 'Verification email has been sent.',
    );
  }

  Future<void> changePassword({
    required String currentPassword,
    required String newPassword,
  }) async {
    final expectedGeneration = _sessionGeneration;
    await core.http.post<void>(
      changePasswordEndpoint,
      data: {
        'currentPassword': currentPassword,
        'newPassword': newPassword,
      },
      authMode: MebablAuthMode.user,
    );

    // The backend revokes every AccountSession when the password changes.
    // Clear only the session whose credentials authorized this operation.
    await clearLocalSessionIfCurrent(expectedGeneration);
  }

  Future<void> dispose() async {
    core.removeAuthInterceptor();
    await session.dispose();
  }

  Future<int> _storeSession(MebablLoginResponse result) async {
    final generation = ++_sessionGeneration;
    _lastRefreshResponse = null;
    await _enqueueStorageMutation(() async {
      if (generation != _sessionGeneration) {
        throw _sessionChangedDuringRefresh();
      }
      await core.tokenStorage.saveTokens(
        accessToken: result.accessToken,
        refreshToken: result.refreshToken,
      );
    });
    return generation;
  }

  Future<void> _tryLoadCurrentUser({required int expectedGeneration}) async {
    if (expectedGeneration != _sessionGeneration) return;

    try {
      final user = await me();
      if (expectedGeneration == _sessionGeneration) {
        session.signedIn(user);
      }
    } on MebablException catch (error) {
      // A late response from a prior login must not clear or overwrite a newer
      // session that was established while /me was in flight.
      if (expectedGeneration != _sessionGeneration) return;

      if (error.isUnauthorized) {
        await clearLocalSession();
        rethrow;
      }
      if (error.isClientError && !error.isRateLimited) {
        rethrow;
      }
      // Authentication itself succeeded. Preserve tokens after transient
      // network/server errors; initialize() or reload() can hydrate the user.
    }
  }

  MebablLoginResponse _parseLoginResponse(
    Map<String, dynamic>? data,
    String emptyMessage,
  ) {
    if (data == null) {
      throw MebablException(message: emptyMessage);
    }

    try {
      return MebablLoginResponse.fromJson(data);
    } on FormatException catch (error) {
      throw MebablException(
        message: emptyMessage,
        cause: error,
      );
    }
  }

  String _readMessage(
    Map<String, dynamic>? data, {
    required String fallback,
  }) {
    final message = data?['message'];
    if (message is String && message.trim().isNotEmpty) {
      return message.trim();
    }
    return fallback;
  }

  bool _isTokenExpired(String token) {
    try {
      final parts = token.split('.');
      if (parts.length != 3) return true;

      final normalizedPayload = base64Url.normalize(parts[1]);
      final payload = utf8.decode(base64Url.decode(normalizedPayload));
      final decoded = jsonDecode(payload);
      if (decoded is! Map) return true;

      final expiration = decoded['exp'];
      if (expiration is! num) return true;

      final expiresAt = DateTime.fromMillisecondsSinceEpoch(
        expiration.toInt() * 1000,
        isUtc: true,
      );

      return !DateTime.now().toUtc().add(clockSkew).isBefore(expiresAt);
    } catch (_) {
      return true;
    }
  }
}
