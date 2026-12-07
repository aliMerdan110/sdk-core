import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Secure storage dedicated to the limited public Application JWT.
/// Each configured Application/platform receives its own storage key.
class MebablApplicationTokenStorage {
  static const String _accessTokenKey =
      'mebabl_public_application_access_token';

  final FlutterSecureStorage _storage;
  final String? _namespace;

  MebablApplicationTokenStorage({
    FlutterSecureStorage? storage,
    String? namespace,
  })  : _storage = storage ?? const FlutterSecureStorage(),
        _namespace = _normalizeNamespace(namespace);

  static String? _normalizeNamespace(String? value) {
    final normalized = value?.trim();
    return normalized == null || normalized.isEmpty ? null : normalized;
  }

  String get _scopedAccessTokenKey {
    final namespace = _namespace;
    if (namespace == null) return _accessTokenKey;
    final encoded =
        base64Url.encode(utf8.encode(namespace)).replaceAll('=', '');
    return '${_accessTokenKey}_$encoded';
  }

  Future<void> saveToken(String accessToken) {
    if (accessToken.trim().isEmpty) {
      throw ArgumentError.value(
          accessToken, 'accessToken', 'Must not be empty.');
    }
    return _storage.write(key: _scopedAccessTokenKey, value: accessToken);
  }

  Future<String?> getToken() => _storage.read(key: _scopedAccessTokenKey);

  Future<void> clear() => _storage.delete(key: _scopedAccessTokenKey);
}
