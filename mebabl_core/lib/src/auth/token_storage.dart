import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Secure storage for the user session managed by `mebabl_auth`.
///
/// Application tokens use a separate storage class and a separate key.
/// When a namespace is supplied, the pair is isolated by Application and
/// platform so another client application cannot overwrite this session.
class MebablTokenStorage {
  static const String _accessTokenKey = 'mebabl_access_token';
  static const String _refreshTokenKey = 'mebabl_refresh_token';

  final FlutterSecureStorage _storage;
  final String? _namespace;

  MebablTokenStorage({
    FlutterSecureStorage? storage,
    String? namespace,
  })  : _storage = storage ?? const FlutterSecureStorage(),
        _namespace = _normalizeNamespace(namespace);

  static String? _normalizeNamespace(String? value) {
    final normalized = value?.trim();
    return normalized == null || normalized.isEmpty ? null : normalized;
  }

  String _key(String baseKey) {
    final namespace = _namespace;
    if (namespace == null) return baseKey;
    final encoded =
        base64Url.encode(utf8.encode(namespace)).replaceAll('=', '');
    return '${baseKey}_$encoded';
  }

  String get _scopedAccessTokenKey => _key(_accessTokenKey);
  String get _scopedRefreshTokenKey => _key(_refreshTokenKey);

  Future<void> saveTokens({
    required String accessToken,
    required String refreshToken,
  }) async {
    if (accessToken.trim().isEmpty || refreshToken.trim().isEmpty) {
      throw ArgumentError('Access token and refresh token must not be empty.');
    }

    try {
      // Write sequentially. If either write fails, remove both values so a
      // partially updated pair cannot be mistaken for a valid session.
      await _storage.write(
        key: _scopedAccessTokenKey,
        value: accessToken,
      );
      await _storage.write(
        key: _scopedRefreshTokenKey,
        value: refreshToken,
      );
    } catch (_) {
      try {
        await clear();
      } catch (_) {
        // Preserve the original secure-storage write failure.
      }
      rethrow;
    }
  }

  Future<String?> getAccessToken() => _storage.read(key: _scopedAccessTokenKey);

  Future<String?> getRefreshToken() =>
      _storage.read(key: _scopedRefreshTokenKey);

  Future<void> saveAccessToken(String accessToken) {
    if (accessToken.trim().isEmpty) {
      throw ArgumentError.value(
          accessToken, 'accessToken', 'Must not be empty.');
    }
    return _storage.write(key: _scopedAccessTokenKey, value: accessToken);
  }

  Future<void> saveRefreshToken(String refreshToken) {
    if (refreshToken.trim().isEmpty) {
      throw ArgumentError.value(
          refreshToken, 'refreshToken', 'Must not be empty.');
    }
    return _storage.write(key: _scopedRefreshTokenKey, value: refreshToken);
  }

  Future<bool> hasSession() async {
    final accessToken = await getAccessToken();
    final refreshToken = await getRefreshToken();
    return accessToken != null &&
        accessToken.isNotEmpty &&
        refreshToken != null &&
        refreshToken.isNotEmpty;
  }

  Future<void> clear() async {
    await _storage.delete(key: _scopedAccessTokenKey);
    await _storage.delete(key: _scopedRefreshTokenKey);
  }
}
