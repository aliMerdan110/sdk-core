import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:mebabl_core/mebabl_core.dart';

import 'models/call_history_page.dart';
import 'models/call_session.dart';

/// REST access to the authenticated user's call history.
///
/// Call lifecycle methods intentionally live on [MebablCallClient] because
/// the backend exposes StartCall/AcceptCall/RelayCallSignal through SignalR.
class MebablCallsService {
  static const String defaultBasePath = '/api/sdk/calls';
  static const int maximumPageSize = 100;

  final MebablCore core;
  final String basePath;

  MebablCallsService({required this.core, String basePath = defaultBasePath})
    : basePath = _normalizeBasePath(basePath);

  static String _normalizeBasePath(String value) {
    final normalized = value.trim();
    if (normalized.isEmpty || !normalized.startsWith('/')) {
      throw ArgumentError.value(
        value,
        'basePath',
        'basePath must be a non-empty absolute API path.',
      );
    }
    return normalized.replaceFirst(RegExp(r'/+$'), '');
  }

  Future<MebablCallHistoryPage> getHistory({
    int offset = 0,
    int limit = 30,
    CancelToken? cancelToken,
  }) async {
    if (offset < 0 || limit < 1 || limit > maximumPageSize) {
      throw ArgumentError(
        'Offset must be non-negative and limit must be 1–$maximumPageSize.',
      );
    }
    final response = await core.http.get<Object>(
      basePath,
      queryParameters: {'offset': offset, 'limit': limit},
      authMode: MebablAuthMode.user,
      cancelToken: cancelToken,
    );
    return MebablCallHistoryPage.fromJson(_decode(response.data));
  }

  Future<MebablCallSession> getCall({
    required String callId,
    CancelToken? cancelToken,
  }) async {
    final id = _requireGuid(callId, 'callId');
    final response = await core.http.get<Object>(
      '$basePath/$id',
      authMode: MebablAuthMode.user,
      cancelToken: cancelToken,
    );
    return MebablCallSession.fromJson(_decode(response.data));
  }

  Object? _decode(Object? value) => value is String ? jsonDecode(value) : value;

  String _requireGuid(String value, String name) {
    final normalized = value.trim();
    if (!_guidPattern.hasMatch(normalized)) {
      throw ArgumentError.value(value, name, 'A valid GUID is required.');
    }
    return normalized;
  }

  static final RegExp _guidPattern = RegExp(
    r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
  );
}
