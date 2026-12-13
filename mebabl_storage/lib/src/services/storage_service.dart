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
      _ownsDeliveryDio = deliveryClient == null {
    // Delivery links are bearer URLs. Never forward Core credentials or request
    // context to the CDN/API content host, including from an injected Dio client.
    _removeSensitiveDeliveryHeaders(_deliveryDio.options.headers);
    _deliveryDio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          _removeSensitiveDeliveryHeaders(options.headers);
          handler.next(options);
        },
      ),
    );
  }

  /// Releases the isolated delivery client owned by this service.
  /// Call when the service is no longer used. The Core SDK client is not closed.
  void dispose() {
    if (_ownsDeliveryDio) _deliveryDio.close(force: true);
  }

  static void _removeSensitiveDeliveryHeaders(Map<String, dynamic> headers) {
    const names = {
      'authorization',
      'proxy-authorization',
      'cookie',
      'cookie2',
      'x-application-id',
      'x-platform-id',
      'x-request-id',
    };
    final matches = headers.keys
        .where((key) => names.contains(key.toLowerCase()))
        .toList(growable: false);
    for (final key in matches) {
      headers.remove(key);
    }
  }

  /// Uploads an image or video to Project Media.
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
      throw ArgumentError.value(
        filePath,
        'filePath',
        'A local file path is required.',
      );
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
    final resolvedContentType = _resolveContentType(
      normalizedName,
      contentType,
    );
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
    final response = await core.http.get<Object?>(
      '$basePath/$id',
      cancelToken: cancelToken,
      authMode: MebablAuthMode.user,
    );
    return MebablMediaAsset.fromJson(
      _requireMap(response.data),
      resolveUrl: _resolveContentUrl,
    );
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

    final response = await core.http.get<Object?>(
      basePath,
      queryParameters: {
        'page': page,
        'pageSize': pageSize,
        if (kind != null) 'kind': kind.value,
        if (status != null) 'status': status.value,
        if (visibility != null) 'visibility': visibility.value,
      },
      cancelToken: cancelToken,
      authMode: MebablAuthMode.user,
    );
    return MebablMediaAssetPage.fromJson(
      _requireMap(response.data),
      resolveUrl: _resolveContentUrl,
    );
  }

  /// Changes the visibility of an asset. Storage Rules still govern access.
  Future<void> changeVisibility({
    required String mediaId,
    required MebablMediaVisibility visibility,
    CancelToken? cancelToken,
  }) async {
    final id = _requireGuid(mediaId, 'mediaId');
    await core.http.patch<Object?>(
      '$basePath/$id/visibility',
      data: {'visibility': visibility.value},
      cancelToken: cancelToken,
      authMode: MebablAuthMode.user,
    );
  }

  /// Creates a short-lived, server-authorized delivery URL for an original or variant.
  ///
  /// The backend requires either a User JWT or a Public Application JWT even
  /// though the delivery-link controller permits anonymous HTTP routing. Use
  /// [MebablAuthMode.application] for public resources readable by public rules.
  /// Pass [MebablMediaVariantKind.hlsMasterPlaylist] for HLS video playback.
  /// Treat the returned URL as a bearer capability and do not persist or log it.
  Future<MebablMediaDeliveryLink> createDeliveryLink({
    required String mediaId,
    MebablMediaVariantKind? variantKind,
    MebablAuthMode authMode = MebablAuthMode.user,
    @Deprecated('Use authMode: MebablAuthMode.application for public delivery.')
    bool? authenticated,
    CancelToken? cancelToken,
  }) async {
    final id = _requireGuid(mediaId, 'mediaId');
    final effectiveAuthMode = _resolveDeliveryAuthMode(
      authMode: authMode,
      authenticated: authenticated,
    );
    final response = await core.http.get<Object?>(
      '$basePath/$id/delivery-link',
      queryParameters: {
        if (variantKind != null) 'variantKind': variantKind.value,
      },
      cancelToken: cancelToken,
      authMode: effectiveAuthMode,
    );
    return MebablMediaDeliveryLink.fromJson(
      _requireMap(response.data),
      resolveUrl: resolveUrl,
    );
  }

  /// Resolves a backend-relative URL using Core's validated HTTP(S) resolver.
  /// Absolute signed CDN URLs are preserved; unsafe schemes and network-path
  /// references are rejected by Core.
  Uri resolveUrl(String contentUrl) => core.http.resolveUrl(contentUrl);

  String _resolveContentUrl(String contentUrl) =>
      resolveUrl(contentUrl).toString();

  MebablAuthMode _resolveDeliveryAuthMode({
    required MebablAuthMode authMode,
    required bool? authenticated,
  }) {
    // Backward compatibility: false historically meant public delivery. The
    // backend requires a Public Application JWT, not an anonymous request.
    final effective = authenticated == null
        ? authMode
        : authenticated
        ? MebablAuthMode.user
        : MebablAuthMode.application;
    if (effective == MebablAuthMode.none) {
      throw ArgumentError.value(
        effective,
        'authMode',
        'Media delivery-link issuance requires a User or Public Application JWT.',
      );
    }
    return effective;
  }

  /// Downloads an original or generated variant into memory.
  /// Use [openRead] for large media or use the delivery URL directly in a player.
  Future<Uint8List> downloadBytes({
    required String mediaId,
    MebablMediaVariantKind? variantKind,
    String? range,
    MebablAuthMode authMode = MebablAuthMode.user,
    @Deprecated('Use authMode: MebablAuthMode.application for public delivery.')
    bool? authenticated,
    CancelToken? cancelToken,
  }) async {
    final link = await createDeliveryLink(
      mediaId: mediaId,
      variantKind: variantKind,
      authMode: _resolveDeliveryAuthMode(
        authMode: authMode,
        authenticated: authenticated,
      ),
      cancelToken: cancelToken,
    );
    final headers = _rangeHeader(range);
    try {
      final response = await _deliveryDio.getUri<List<int>>(
        link.url,
        cancelToken: cancelToken,
        options: Options(responseType: ResponseType.bytes, headers: headers),
      );
      final data = response.data;
      return data == null ? Uint8List(0) : Uint8List.fromList(data);
    } on DioException catch (error) {
      throw core.http.toMebablException(error);
    }
  }

  /// Opens an original or generated variant as a byte stream.
  Future<MebablMediaContentStream> openRead({
    required String mediaId,
    MebablMediaVariantKind? variantKind,
    String? range,
    MebablAuthMode authMode = MebablAuthMode.user,
    @Deprecated('Use authMode: MebablAuthMode.application for public delivery.')
    bool? authenticated,
    CancelToken? cancelToken,
  }) async {
    final link = await createDeliveryLink(
      mediaId: mediaId,
      variantKind: variantKind,
      authMode: _resolveDeliveryAuthMode(
        authMode: authMode,
        authenticated: authenticated,
      ),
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
        contentLength: int.tryParse(
          response.headers.value(Headers.contentLengthHeader) ?? '',
        ),
        contentRange: response.headers.value('content-range'),
        statusCode: response.statusCode ?? 200,
      );
    } on DioException catch (error) {
      throw core.http.toMebablException(error);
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
    await core.http.delete<Object?>(
      '$basePath/$id',
      cancelToken: cancelToken,
      authMode: MebablAuthMode.user,
    );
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
    final response = await core.http.postMultipart<Object?>(
      '$basePath/upload',
      data: formData,
      cancelToken: cancelToken,
      onSendProgress: onSendProgress,
      authMode: MebablAuthMode.user,
    );
    return MebablMediaAsset.fromJson(
      _requireMap(response.data),
      resolveUrl: _resolveContentUrl,
    );
  }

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
    return _normalizeContentType(
      lookupMimeType(fileName) ?? 'application/octet-stream',
    );
  }

  String _normalizeContentType(String value) {
    final normalized = value.trim().toLowerCase();
    if (!RegExp(
      r'^[a-z0-9!#$&^_.+-]+/[a-z0-9!#$&^_.+-]+$',
    ).hasMatch(normalized)) {
      throw ArgumentError.value(
        value,
        'contentType',
        'A valid MIME content type is required.',
      );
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
    if (!RegExp(r'^bytes=\d*-\d*$').hasMatch(normalized) ||
        normalized == 'bytes=-') {
      throw ArgumentError.value(
        value,
        'range',
        'Use a valid HTTP byte range, e.g. bytes=0-1023.',
      );
    }
    return {'Range': normalized};
  }

  String _requireGuid(String value, String fieldName) {
    final normalized = value.trim();
    if (!RegExp(
      r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
    ).hasMatch(normalized)) {
      throw ArgumentError.value(value, fieldName, 'A valid GUID is required.');
    }
    return normalized;
  }

  Map<String, dynamic> _requireMap(Object? value) {
    if (value is Map<String, dynamic>) return value;
    if (value is Map) return Map<String, dynamic>.from(value);
    throw const FormatException(
      'The Media endpoint returned an invalid response.',
    );
  }
}

/// Preferred semantic name for new code. It inherits the single Storage/Media
/// implementation and does not introduce a second API client or lifecycle.
class MebablMediaService extends MebablStorageService {
  MebablMediaService({required super.core, super.deliveryClient});
}
