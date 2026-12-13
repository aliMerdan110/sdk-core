import 'dart:convert';
import 'dart:math';

import 'package:dio/dio.dart';

import '../auth/token_storage.dart';
import '../config/mebabl_config.dart';
import '../errors/mebabl_exception.dart';
import 'mebabl_auth_mode.dart';

/// Shared Dio client used by the Mebabl SDK packages.
///
/// Every request defaults to [MebablAuthMode.none]. Callers must explicitly
/// choose `application` or `user` for protected endpoints. This prevents an
/// Application JWT from being sent to user endpoints, or vice versa.
class MebablHttpClient {
  static const String authModeExtraKey = 'mebabl.authMode';
  static const String apiRequestExtraKey = 'mebabl.apiRequest';
  static const String requestIdHeader = 'X-Request-ID';

  final MebablConfig config;
  final MebablTokenStorage tokenStorage;
  late final Dio _dio;

  MebablHttpClient({
    required this.config,
    MebablTokenStorage? tokenStorage,
    Dio? dio,
  }) : tokenStorage = tokenStorage ?? MebablTokenStorage() {
    _dio = dio ?? Dio();
    _dio.options
      ..baseUrl = config.baseUrl
      ..connectTimeout = const Duration(seconds: 15)
      ..receiveTimeout = const Duration(seconds: 30)
      ..sendTimeout = const Duration(seconds: 30)
      ..headers.addAll(const {
        'Accept': 'application/json',
        'Content-Type': 'application/json',
      });

    // Never inherit credentials or caller-controlled scope identifiers from
    // an injected Dio instance. Authentication is selected per request below.
    _removeHeader(_dio.options.headers, 'Authorization');
    _removeHeader(_dio.options.headers, 'X-Application-Id');
    _removeHeader(_dio.options.headers, 'X-Platform-Id');
    _removeHeader(_dio.options.headers, requestIdHeader);

    // The backend derives Project and Application scope exclusively from
    // validated JWT claims. Client-supplied scope headers are not authority.
    // Request correlation is limited to the configured API origin.
    _dio.interceptors.add(InterceptorsWrapper(
      onRequest: (options, handler) {
        final isApiRequest = isBackendRequest(options);
        options.extra[apiRequestExtraKey] = isApiRequest;

        // Never allow request-level or inherited credentials to bypass the
        // explicit MebablAuthMode contract. The dedicated auth interceptors
        // run after this interceptor and attach the correct token, if any.
        _removeHeader(options.headers, 'Authorization');
        _removeHeader(options.headers, 'X-Application-Id');
        _removeHeader(options.headers, 'X-Platform-Id');

        if (isApiRequest) {
          options.headers[requestIdHeader] = _createRequestId();
        } else {
          // Signed storage/CDN requests must not receive API correlation data.
          _removeHeader(options.headers, requestIdHeader);
        }

        handler.next(options);
      },
    ));
  }

  Dio get dio => _dio;

  /// Resolves a URL returned by a Babilo API contract.
  ///
  /// Absolute HTTP(S) URLs (including signed CDN/storage URLs) are preserved.
  /// Root-relative API paths are resolved against the configured API origin,
  /// while path-relative values are resolved beneath [config.baseUrl].
  /// Non-HTTP schemes and network-path references are rejected.
  Uri resolveUrl(String value) {
    final input = value.trim();
    if (input.isEmpty) {
      throw const FormatException('A non-empty URL is required.');
    }

    final parsed = Uri.tryParse(input);
    if (parsed == null) {
      throw FormatException('The URL is invalid: $value');
    }

    if (parsed.hasScheme) {
      if ((parsed.scheme.toLowerCase() != 'http' &&
              parsed.scheme.toLowerCase() != 'https') ||
          parsed.host.isEmpty ||
          parsed.userInfo.isNotEmpty) {
        throw FormatException('Only absolute HTTP(S) URLs are supported: $value');
      }
      return parsed;
    }

    if (parsed.hasAuthority || input.startsWith('//') || input.startsWith('\\')) {
      throw FormatException('Network-path URLs are not supported: $value');
    }

    final apiBase = Uri.parse(config.baseUrl);
    final origin = Uri(
      scheme: apiBase.scheme,
      host: apiBase.host,
      port: apiBase.hasPort ? apiBase.port : null,
    );

    if (input.startsWith('/')) {
      return origin.resolveUri(parsed);
    }

    final base = Uri.parse('${config.baseUrl.replaceFirst(RegExp(r'/+$'), '')}/');
    return base.resolveUri(parsed);
  }

  String _createRequestId() {
    final random = Random.secure();
    return List<int>.generate(16, (_) => random.nextInt(256))
        .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
        .join();
  }

  /// Whether a request resolves to the configured Babilo API origin.
  ///
  /// Path differences are allowed because [config.baseUrl] may include an API
  /// prefix. Scheme, host, and effective port must match exactly.
  bool isBackendRequest(RequestOptions options) {
    final apiUri = Uri.parse(config.baseUrl);
    final requestUri = options.uri;

    return requestUri.scheme.toLowerCase() == apiUri.scheme.toLowerCase() &&
        requestUri.host.toLowerCase() == apiUri.host.toLowerCase() &&
        _effectivePort(requestUri) == _effectivePort(apiUri);
  }

  int _effectivePort(Uri uri) {
    if (uri.hasPort) return uri.port;
    if (uri.scheme == 'https') return 443;
    if (uri.scheme == 'http') return 80;
    return -1;
  }

  void _removeHeader(Map<String, dynamic> headers, String name) {
    final normalizedName = name.toLowerCase();
    final matches = headers.keys
        .where((key) => key.toLowerCase() == normalizedName)
        .toList(growable: false);
    for (final key in matches) {
      headers.remove(key);
    }
  }

  void addInterceptor(Interceptor interceptor) {
    if (!_dio.interceptors.contains(interceptor)) {
      _dio.interceptors.add(interceptor);
    }
  }

  void removeInterceptor(Interceptor interceptor) {
    _dio.interceptors.remove(interceptor);
  }

  Options _buildOptions({
    required MebablAuthMode authMode,
    Map<String, dynamic>? headers,
    ResponseType? responseType,
    String? contentType,
    Map<String, dynamic>? extra,
  }) {
    return Options(
      headers: headers,
      responseType: responseType,
      contentType: contentType,
      extra: {
        ...?extra,
        authModeExtraKey: authMode,
      },
    );
  }

  Future<Response<T>> get<T>(
    String path, {
    Map<String, dynamic>? queryParameters,
    Map<String, dynamic>? headers,
    ResponseType? responseType,
    MebablAuthMode authMode = MebablAuthMode.none,
    CancelToken? cancelToken,
  }) {
    return _execute<T>(() => _dio.get<T>(
          path,
          queryParameters: queryParameters,
          cancelToken: cancelToken,
          options: _buildOptions(
            authMode: authMode,
            headers: headers,
            responseType: responseType,
          ),
        ));
  }

  Future<Response<T>> post<T>(
    String path, {
    dynamic data,
    Map<String, dynamic>? queryParameters,
    Map<String, dynamic>? headers,
    ResponseType? responseType,
    MebablAuthMode authMode = MebablAuthMode.none,
    CancelToken? cancelToken,
  }) {
    return _execute<T>(() => _dio.post<T>(
          path,
          data: data,
          queryParameters: queryParameters,
          cancelToken: cancelToken,
          options: _buildOptions(
            authMode: authMode,
            headers: headers,
            responseType: responseType,
          ),
        ));
  }

  Future<Response<T>> postMultipart<T>(
    String path, {
    required FormData data,
    Map<String, dynamic>? headers,
    MebablAuthMode authMode = MebablAuthMode.none,
    CancelToken? cancelToken,
    ProgressCallback? onSendProgress,
  }) {
    return _execute<T>(() => _dio.post<T>(
          path,
          data: data,
          cancelToken: cancelToken,
          onSendProgress: onSendProgress,
          options: _buildOptions(
            authMode: authMode,
            contentType: 'multipart/form-data',
            headers: headers,
          ),
        ));
  }

  Future<Response<T>> put<T>(
    String path, {
    dynamic data,
    Map<String, dynamic>? queryParameters,
    Map<String, dynamic>? headers,
    ResponseType? responseType,
    MebablAuthMode authMode = MebablAuthMode.none,
    CancelToken? cancelToken,
  }) {
    return _execute<T>(() => _dio.put<T>(
          path,
          data: data,
          queryParameters: queryParameters,
          cancelToken: cancelToken,
          options: _buildOptions(
            authMode: authMode,
            headers: headers,
            responseType: responseType,
          ),
        ));
  }

  Future<Response<T>> patch<T>(
    String path, {
    dynamic data,
    Map<String, dynamic>? queryParameters,
    Map<String, dynamic>? headers,
    ResponseType? responseType,
    MebablAuthMode authMode = MebablAuthMode.none,
    CancelToken? cancelToken,
  }) {
    return _execute<T>(() => _dio.patch<T>(
          path,
          data: data,
          queryParameters: queryParameters,
          cancelToken: cancelToken,
          options: _buildOptions(
            authMode: authMode,
            headers: headers,
            responseType: responseType,
          ),
        ));
  }

  Future<Response<T>> delete<T>(
    String path, {
    dynamic data,
    Map<String, dynamic>? queryParameters,
    Map<String, dynamic>? headers,
    ResponseType? responseType,
    MebablAuthMode authMode = MebablAuthMode.none,
    CancelToken? cancelToken,
  }) {
    return _execute<T>(() => _dio.delete<T>(
          path,
          data: data,
          queryParameters: queryParameters,
          cancelToken: cancelToken,
          options: _buildOptions(
            authMode: authMode,
            headers: headers,
            responseType: responseType,
          ),
        ));
  }

  /// Sends a POST request to an absolute or relative URL.
  ///
  /// This is useful for an external upload target. Application context and
  /// bearer credentials are never attached to a request outside the API origin.
  Future<Response<T>> postUrl<T>(
    String url, {
    dynamic data,
    Map<String, dynamic>? queryParameters,
    Map<String, dynamic>? headers,
    ResponseType? responseType,
    MebablAuthMode authMode = MebablAuthMode.none,
    CancelToken? cancelToken,
  }) {
    return _execute<T>(() => _dio.post<T>(
          url,
          data: data,
          queryParameters: queryParameters,
          cancelToken: cancelToken,
          options: _buildOptions(
            authMode: authMode,
            headers: headers,
            responseType: responseType,
          ),
        ));
  }

  Future<Response<T>> _execute<T>(
    Future<Response<T>> Function() operation,
  ) async {
    try {
      return await operation();
    } on DioException catch (error) {
      throw _mapException(error);
    }
  }

  /// Converts a Dio failure from an isolated transport (for example, a
  /// signed media/CDN download client) into the same SDK error contract used
  /// by Core-managed API requests.
  MebablException toMebablException(DioException error) =>
      _mapException(error);

  MebablException _mapException(DioException error) {
    final nested = error.error;
    if (nested is MebablException) return nested;

    final statusCode = error.response?.statusCode;
    final responseData = _decodeResponseData(error.response?.data);
    final message = _extractServerMessage(responseData) ??
        _defaultMessage(error, statusCode);
    final responseRequestId =
        _extractString(responseData, const ['requestId', 'requestID']);
    final headerRequestId = error.response?.headers.value(requestIdHeader);

    return MebablException(
      message: message,
      statusCode: statusCode,
      data: responseData,
      code: error.type.name,
      serverCode: _extractString(responseData, const ['code', 'errorCode']),
      requestId: responseRequestId ?? headerRequestId,
      validationErrors: _extractValidationErrors(responseData),
      requestPath: error.requestOptions.path,
      cause: nested,
    );
  }

  Object? _decodeResponseData(Object? data) {
    final text = data is List<int>
        ? utf8.decode(data, allowMalformed: true)
        : data is String
            ? data
            : null;
    if (text == null) return data;
    try {
      return jsonDecode(text);
    } on FormatException {
      return text;
    }
  }

  String? _extractServerMessage(dynamic responseData) {
    return _extractString(responseData, const ['message', 'detail', 'title', 'error']);
  }

  String? _extractString(dynamic value, List<String> keys) {
    if (value is! Map) return null;
    for (final key in keys) {
      final candidate = value[key];
      if (candidate is String && candidate.trim().isNotEmpty) {
        return candidate.trim();
      }
    }
    return null;
  }

  Map<String, List<String>> _extractValidationErrors(dynamic responseData) {
    if (responseData is! Map) return const {};

    final source = responseData['validationErrors'] ?? responseData['errors'];
    final parsed = <String, List<String>>{};

    if (source is Map) {
      for (final entry in source.entries) {
        final key = entry.key.toString();
        final value = entry.value;
        final messages = value is List
            ? value
                .whereType<String>()
                .where((item) => item.trim().isNotEmpty)
                .toList()
            : value is String && value.trim().isNotEmpty
                ? <String>[value.trim()]
                : <String>[];
        if (key.isNotEmpty && messages.isNotEmpty) {
          parsed[key] = List<String>.unmodifiable(messages);
        }
      }
    } else if (source is List) {
      for (final item in source) {
        if (item is! Map) continue;
        final field = item['field'] ?? item['propertyName'];
        final message = item['message'] ?? item['errorMessage'];
        if (field is String &&
            field.isNotEmpty &&
            message is String &&
            message.trim().isNotEmpty) {
          parsed.putIfAbsent(field, () => <String>[]).add(message.trim());
        }
      }
    }

    return Map.unmodifiable(parsed.map(
      (key, value) => MapEntry(key, List<String>.unmodifiable(value)),
    ));
  }

  String _defaultMessage(DioException error, int? statusCode) {
    if (statusCode != null) {
      if (statusCode == 429) {
        return 'Too many requests. Please try again later.';
      }
      if (statusCode >= 500) {
        return 'The server could not complete the request.';
      }
      return 'The request failed with status $statusCode.';
    }

    switch (error.type) {
      case DioExceptionType.connectionTimeout:
        return 'The connection timed out.';
      case DioExceptionType.sendTimeout:
        return 'Sending the request timed out.';
      case DioExceptionType.receiveTimeout:
        return 'Receiving the response timed out.';
      case DioExceptionType.connectionError:
        return 'Could not connect to the Mebabl server.';
      case DioExceptionType.cancel:
        return 'The request was cancelled.';
      case DioExceptionType.badCertificate:
        return 'The server certificate could not be trusted.';
      case DioExceptionType.badResponse:
        return 'The server returned an invalid response.';
      case DioExceptionType.unknown:
        return 'A network or unexpected communication error occurred.';
      default:
        return 'A network or unexpected communication error occurred.';
    }
  }

  void close({bool force = false}) {
    _dio.close(force: force);
  }
}
