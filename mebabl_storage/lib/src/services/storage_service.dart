import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:http_parser/http_parser.dart';
import 'package:mebabl_core/mebabl_core.dart';
import 'package:mime/mime.dart';

import '../models/media_asset.dart';
import '../models/media_asset_page.dart';
import '../models/media_content_stream.dart';
import '../models/media_delivery_link.dart';
import '../models/media_enums.dart';

/// Reports upload progress in bytes sent and total request bytes.
typedef MebablStorageUploadProgressCallback =
    void Function(int sentBytes, int totalBytes);

/// Project-wide media operations backed by the unified Project Media Engine.
///
/// A MediaAsset is uploaded once and then referenced by its ID from Commerce,
/// profiles, content, stories, and chat. Removing a resource attachment belongs
/// to that resource's SDK. Deleting the MediaAsset itself is separate and the
/// backend rejects deletion while protected resource references remain.
class MebablStorageService {
  static const String basePath = '/api/sdk/media';
  static const int maximumUploadBytes = 512 * 1024 * 1024;
  static const int maximumPageSize = 100;
  static const int maximumFileNameLength = 255;

  final MebablCore core;
  final Dio _deliveryDio;
  final bool _ownsDeliveryDio;

  MebablStorageService({required this.core, Dio? deliveryClient})
      : _deliveryDio = deliveryClient ?? Dio(),
        _ownsDeliveryDio = deliveryClient == null;

  /// Releases the isolated delivery client owned by this service.
  /// Call when the service is no longer used. The Core SDK client is not closed.
  void dispose() {
    if (_ownsDeliveryDio) _deliveryDio.close(force: true);
  }

  /// Uploads an image, video, audio file, or supported document to Project Media.
  ///
  /// The server selects the Project's default bucket and generates all physical
  /// storage keys. No bucket, path, provider, or object key is supplied by the
  /// application. Processing continues asynchronously after this call returns.
  Future<MebablMediaAsset> uploadFile({
    required String filePath,
    String? fileName,
    MebablMediaVisibility visibility = MebablMediaVisibility.private,
    String? contentType,
    MebablStorageUploadProgressCallback? onSendProgress,
    CancelToken? cancelToken,
  }) async {
    final normalizedPath = filePath.trim();
    if (normalizedPath.isEmpty) {
      throw ArgumentError.value(filePath, 'filePath', 'A local file path is required.');
    }

    final resolvedName = _resolveFileName(normalizedPath, fileName);
    final resolvedContentType = _resolveContentType(resolvedName, contentType);
    final file = await MultipartFile.fromFile(
      normalizedPath,
      filename: resolvedName,
      contentType: MediaType.parse(resolvedContentType),
    );
    _validateUploadSize(file.length);

    return _upload(
      file,
      visibility: visibility,
      onSendProgress: onSendProgress,
      cancelToken: cancelToken,
    );
  }

  /// Uploads bytes, including bytes returned by a file picker or generated in memory.
  /// Suitable for Flutter Web and native Flutter applications.
  Future<MebablMediaAsset> uploadBytes({
    required List<int> bytes,
    required String fileName,
    MebablMediaVisibility visibility = MebablMediaVisibility.private,
    String? contentType,
    MebablStorageUploadProgressCallback? onSendProgress,
    CancelToken? cancelToken,
  }) async {
    if (bytes.isEmpty) {
      throw ArgumentError.value(bytes, 'bytes', 'The uploaded file is empty.');
    }
    _validateUploadSize(bytes.length);

    final normalizedName = _validateFileName(fileName);
    final resolvedContentType = _resolveContentType(normalizedName, contentType);
    final file = MultipartFile.fromBytes(
      bytes,
      filename: normalizedName,
      contentType: MediaType.parse(resolvedContentType),
    );

    return _upload(
      file,
      visibility: visibility,
      onSendProgress: onSendProgress,
      cancelToken: cancelToken,
    );
  }

  /// Returns one MediaAsset in the current Project, including its ready variants.
  Future<MebablMediaAsset> getMedia({
    required String mediaId,
    CancelToken? cancelToken,
  }) async {
    final id = _requireGuid(mediaId, 'mediaId');
    try {
      final response = await core.http.dio.get<Object?>(
        '$basePath/$id',
        cancelToken: cancelToken,
        options: _userOptions(),
      );
      return MebablMediaAsset.fromJson(_requireMap(response.data));
    } on DioException catch (error) {
      throw _mapDioException(error);
    }
  }

  /// Lists MediaAssets visible in the authenticated user's Project.
  Future<MebablMediaAssetPage> listMedia({
    int page = 1,
    int pageSize = 24,
    MebablMediaKind? kind,
    MebablMediaProcessingStatus? status,
    MebablMediaVisibility? visibility,
    CancelToken? cancelToken,
  }) async {
    if (page < 1) {
      throw ArgumentError.value(page, 'page', 'Page must be at least 1.');
    }
    if (pageSize < 1 || pageSize > maximumPageSize) {
      throw ArgumentError.value(
        pageSize,
        'pageSize',
        'Page size must be between 1 and $maximumPageSize.',
      );
    }

    try {
      final response = await core.http.dio.get<Object?>(
        basePath,
        queryParameters: {
          'page': page,
          'pageSize': pageSize,
          if (kind != null) 'kind': kind.value,
          if (status != null) 'status': status.value,
          if (visibility != null) 'visibility': visibility.value,
        },
        cancelToken: cancelToken,
        options: _userOptions(),
      );
      return MebablMediaAssetPage.fromJson(_requireMap(response.data));
    } on DioException catch (error) {
      throw _mapDioException(error);
    }
  }

  /// Changes the visibility of an asset. Storage Rules still govern access.
  Future<void> changeVisibility({
    required String mediaId,
    required MebablMediaVisibility visibility,
    CancelToken? cancelToken,
  }) async {
    final id = _requireGuid(mediaId, 'mediaId');
    try {
      await core.http.dio.patch<void>(
        '$basePath/$id/visibility',
        data: {'visibility': visibility.value},
        cancelToken: cancelToken,
        options: _userOptions(),
      );
    } on DioException catch (error) {
      throw _mapDioException(error);
    }
  }

  /// Creates a short-lived, server-authorized delivery URL for an original or variant.
  ///
  /// Pass [MebablMediaVariantKind.hlsMasterPlaylist] for HLS video playback.
  /// Treat the returned URL as a bearer capability and do not persist or log it.
  Future<MebablMediaDeliveryLink> createDeliveryLink({
    required String mediaId,
    MebablMediaVariantKind? variantKind,
    bool authenticated = true,
    CancelToken? cancelToken,
  }) async {
    final id = _requireGuid(mediaId, 'mediaId');
    try {
      final response = await core.http.dio.get<Object?>(
        '$basePath/$id/delivery-link',
        queryParameters: {
          if (variantKind != null) 'variantKind': variantKind.value,
        },
        cancelToken: cancelToken,
        options: _authOptions(authenticated: authenticated),
      );
      return MebablMediaDeliveryLink.fromJson(
        _requireMap(response.data),
        resolveUrl: resolveUrl,
      );
    } on DioException catch (error) {
      throw _mapDioException(error);
    }
  }

  /// Resolves a backend-relative media URL against the configured API base URL.
  Uri resolveUrl(String contentUrl) {
    final normalized = contentUrl.trim();
    if (normalized.isEmpty) {
      throw ArgumentError.value(contentUrl, 'contentUrl', 'A content URL is required.');
    }
    final uri = Uri.parse(normalized);
    if (uri.hasScheme) {
      if (uri.scheme != 'http' && uri.scheme != 'https') {
        throw ArgumentError.value(contentUrl, 'contentUrl', 'Only HTTP and HTTPS URLs are supported.');
      }
      return uri;
    }
    return Uri.parse(core.config.baseUrl).resolve(normalized);
  }

  /// Downloads an original or generated variant into memory.
  /// Use [openRead] for large media or use the delivery URL directly in a player.
  Future<Uint8List> downloadBytes({
    required String mediaId,
    MebablMediaVariantKind? variantKind,
    String? range,
    bool authenticated = true,
    CancelToken? cancelToken,
  }) async {
    final link = await createDeliveryLink(
      mediaId: mediaId,
      variantKind: variantKind,
      authenticated: authenticated,
      cancelToken: cancelToken,
    );
    final headers = _rangeHeader(range);
    try {
      final response = await _deliveryDio.getUri<List<int>>(
        link.url,
        cancelToken: cancelToken,
        options: Options(
          responseType: ResponseType.bytes,
          headers: headers,
        ),
      );
      final data = response.data;
      return data == null ? Uint8List(0) : Uint8List.fromList(data);
    } on DioException catch (error) {
      throw _mapDioException(error);
    }
  }

  /// Opens an original or generated variant as a byte stream.
  Future<MebablMediaContentStream> openRead({
    required String mediaId,
    MebablMediaVariantKind? variantKind,
    String? range,
    bool authenticated = true,
    CancelToken? cancelToken,
  }) async {
    final link = await createDeliveryLink(
      mediaId: mediaId,
      variantKind: variantKind,
      authenticated: authenticated,
      cancelToken: cancelToken,
    );
    final headers = _rangeHeader(range);
    try {
      final response = await _deliveryDio.getUri<ResponseBody>(
        link.url,
        cancelToken: cancelToken,
        options: Options(
          responseType: ResponseType.stream,
          receiveTimeout: Duration.zero,
          headers: headers,
        ),
      );
      final body = response.data;
      if (body == null) {
        throw MebablException(
          message: 'The Media delivery endpoint returned an empty stream.',
          statusCode: response.statusCode,
        );
      }
      return MebablMediaContentStream(
        stream: body.stream,
        contentType: response.headers.value(Headers.contentTypeHeader),
        contentLength: int.tryParse(response.headers.value(Headers.contentLengthHeader) ?? ''),
        contentRange: response.headers.value('content-range'),
        statusCode: response.statusCode ?? 200,
      );
    } on DioException catch (error) {
      throw _mapDioException(error);
    }
  }

  /// Permanently deletes an unreferenced MediaAsset and its generated objects.
  ///
  /// The backend returns a conflict while the asset is linked to a product,
  /// profile, post, story, or chat attachment. Remove that resource link through
  /// its owning SDK first; this method never detaches other resources implicitly.
  Future<void> deleteMedia({
    required String mediaId,
    CancelToken? cancelToken,
  }) async {
    final id = _requireGuid(mediaId, 'mediaId');
    try {
      await core.http.dio.delete<void>(
        '$basePath/$id',
        cancelToken: cancelToken,
        options: _userOptions(),
      );
    } on DioException catch (error) {
      throw _mapDioException(error);
    }
  }

  Future<MebablMediaAsset> _upload(
    MultipartFile file, {
    required MebablMediaVisibility visibility,
    required MebablStorageUploadProgressCallback? onSendProgress,
    required CancelToken? cancelToken,
  }) async {
    final formData = FormData.fromMap({
      'file': file,
      'visibility': visibility.value,
    });
    try {
      final response = await core.http.dio.post<Object?>(
        '$basePath/upload',
        data: formData,
        cancelToken: cancelToken,
        onSendProgress: onSendProgress,
        options: _userOptions(contentType: Headers.multipartFormDataContentType),
      );
      return MebablMediaAsset.fromJson(_requireMap(response.data));
    } on DioException catch (error) {
      throw _mapDioException(error);
    }
  }

  Options _userOptions({String? contentType}) => _authOptions(
        authenticated: true,
        contentType: contentType,
      );

  Options _authOptions({
    required bool authenticated,
    String? contentType,
  }) => Options(
        contentType: contentType,
        extra: {
          if (authenticated) MebablHttpClient.authModeExtraKey: MebablAuthMode.user,
        },
      );

  String _resolveFileName(String filePath, String? suppliedName) {
    final candidate = suppliedName?.trim().isNotEmpty == true
        ? suppliedName!.trim()
        : filePath.replaceAll('\\', '/').split('/').last;
    return _validateFileName(candidate);
  }

  String _validateFileName(String value) {
    final normalized = value.trim();
    if (normalized.isEmpty ||
        normalized.length > maximumFileNameLength ||
        normalized.contains('/') ||
        normalized.contains('\\') ||
        normalized == '.' ||
        normalized == '..' ||
        normalized.codeUnits.any((unit) => unit < 32 || unit == 127)) {
      throw ArgumentError.value(value, 'fileName', 'The file name is invalid.');
    }
    return normalized;
  }

  String _resolveContentType(String fileName, String? supplied) {
    if (supplied != null && supplied.trim().isNotEmpty) {
      return _normalizeContentType(supplied);
    }
    return _normalizeContentType(lookupMimeType(fileName) ?? 'application/octet-stream');
  }

  String _normalizeContentType(String value) {
    final normalized = value.trim().toLowerCase();
    if (!RegExp(r'^[a-z0-9!#$&^_.+-]+/[a-z0-9!#$&^_.+-]+$').hasMatch(normalized)) {
      throw ArgumentError.value(value, 'contentType', 'A valid MIME content type is required.');
    }
    return normalized;
  }

  void _validateUploadSize(int size) {
    if (size <= 0 || size > maximumUploadBytes) {
      throw ArgumentError.value(
        size,
        'fileSize',
        'Media uploads must be between 1 byte and 512 MiB. The server applies stricter per-type limits.',
      );
    }
  }

  Map<String, dynamic>? _rangeHeader(String? value) {
    if (value == null) return null;
    final normalized = value.trim();
    if (!RegExp(r'^bytes=\d*-\d*$').hasMatch(normalized) || normalized == 'bytes=-') {
      throw ArgumentError.value(value, 'range', 'Use a valid HTTP byte range, e.g. bytes=0-1023.');
    }
    return {'Range': normalized};
  }

  String _requireGuid(String value, String fieldName) {
    final normalized = value.trim();
    if (!RegExp(r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$').hasMatch(normalized)) {
      throw ArgumentError.value(value, fieldName, 'A valid GUID is required.');
    }
    return normalized;
  }

  Map<String, dynamic> _requireMap(Object? value) {
    if (value is Map<String, dynamic>) return value;
    if (value is Map) return Map<String, dynamic>.from(value);
    throw const FormatException('The Media endpoint returned an invalid response.');
  }

  MebablException _mapDioException(DioException error) {
    final nested = error.error;
    if (nested is MebablException) return nested;
    final data = _decodeErrorData(error.response?.data);
    final statusCode = error.response?.statusCode;
    final message = _extractMessage(data) ?? _fallbackMessage(error, statusCode);
    return MebablException(
      message: message,
      statusCode: statusCode,
      data: data,
      code: error.type.name,
      requestPath: error.requestOptions.path,
      cause: nested ?? error,
    );
  }

  Object? _decodeErrorData(Object? data) {
    final text = data is List<int>
        ? utf8.decode(data, allowMalformed: true)
        : data is String ? data : null;
    if (text == null) return data;
    try {
      return jsonDecode(text);
    } on FormatException {
      return text;
    }
  }

  String? _extractMessage(Object? data) {
    if (data is! Map) return null;
    for (final key in const ['message', 'title', 'error', 'detail']) {
      final value = data[key];
      if (value is String && value.trim().isNotEmpty) return value.trim();
    }
    return null;
  }

  String _fallbackMessage(DioException error, int? statusCode) {
    if (statusCode != null) {
      return switch (statusCode) {
        401 => 'Authentication is required for this Media operation.',
        403 => 'The Media operation was denied by Project security rules.',
        404 => 'The Media asset or requested representation was not found.',
        409 => 'The Media asset is still referenced or cannot be deleted in its current state.',
        413 => 'The Media upload exceeds the server request-size limit.',
        429 => 'Too many Media requests. Please try again later.',
        >= 500 => 'The server could not complete the Media request.',
        _ => 'The Media request failed with status $statusCode.',
      };
    }
    return switch (error.type) {
      DioExceptionType.connectionTimeout => 'The connection to the Babilo server timed out.',
      DioExceptionType.sendTimeout => 'Sending the Media request timed out.',
      DioExceptionType.receiveTimeout => 'Receiving the Media response timed out.',
      DioExceptionType.connectionError => 'Could not connect to the Babilo server.',
      DioExceptionType.cancel => 'The Media request was cancelled.',
      DioExceptionType.badCertificate => 'The server certificate could not be trusted.',
      DioExceptionType.badResponse => 'The server returned an invalid Media response.',
      DioExceptionType.transformTimeout => 'Processing the Media response timed out.',
      DioExceptionType.unknown => 'A network or unexpected Media error occurred.',
    };
  }
}

/// Preferred semantic name for new code. It inherits the single Storage/Media
/// implementation and does not introduce a second API client or lifecycle.
class MebablMediaService extends MebablStorageService {
  MebablMediaService({required super.core, super.deliveryClient});
}
