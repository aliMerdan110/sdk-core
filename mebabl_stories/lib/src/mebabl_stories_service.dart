import 'dart:async';

import 'package:dio/dio.dart';
import 'package:mebabl_core/mebabl_core.dart';
import 'package:mebabl_storage/mebabl_storage.dart';

import '../models/social_story.dart';
import '../models/social_story_group.dart';
import '../models/social_story_viewer.dart';

/// Authenticated Stories API client sharing the Project Media service.
class MebablStoriesService {
  static const String basePath = '/api/sdk/stories';
  static const int maximumPageSize = 100;
  static const int maximumCaptionLength = 300;
  static const int maximumMediaBytes = 100 * 1024 * 1024;
  static const int maximumVideoDurationMilliseconds = 60000;

  final MebablCore core;
  final MebablStorageService mediaService;
  final bool _ownsMediaService;

  MebablStoriesService({
    required this.core,
    MebablStorageService? mediaService,
  })  : mediaService = mediaService ?? MebablStorageService(core: core),
        _ownsMediaService = mediaService == null;

  /// Releases only a Media service created internally by this Stories service.
  void dispose() {
    if (_ownsMediaService) mediaService.dispose();
  }

  Future<List<SocialStoryGroup>> getFeed({int page = 1, int pageSize = 20}) async {
    _validatePage(page, pageSize);
    final response = await core.http.get<dynamic>(
      '$basePath/feed',
      queryParameters: {'page': page, 'pageSize': pageSize},
      authMode: MebablAuthMode.user,
    );
    return _readList(response.data, 'story feed')
        .map(SocialStoryGroup.fromJson)
        .where((group) => group.stories.isNotEmpty)
        .toList(growable: false);
  }

  Future<SocialStoryGroup?> getUserStories(String userId) async {
    final id = _validateId(userId, 'userId');
    try {
      final response = await core.http.get<dynamic>(
        '$basePath/users/$id',
        authMode: MebablAuthMode.user,
      );
      if (response.data == null) return null;
      return SocialStoryGroup.fromJson(_readMap(response.data, 'story group'));
    } on MebablException catch (error) {
      if (error.isNotFound) return null;
      rethrow;
    }
  }

  Future<SocialStory> createStory({
    required String mediaAssetId,
    String? caption,
    String audience = 'Followers',
  }) async {
    final id = _validateId(mediaAssetId, 'mediaAssetId');
    final normalizedCaption = caption?.trim();
    if (normalizedCaption != null && normalizedCaption.length > maximumCaptionLength) {
      throw ArgumentError.value(caption, 'caption', 'Caption is too long.');
    }
    if (audience != 'Followers' && audience != 'Public') {
      throw ArgumentError.value(audience, 'audience', 'Audience must be Followers or Public.');
    }
    final response = await core.http.post<dynamic>(
      basePath,
      data: {
        'mediaAssetId': id,
        'caption': normalizedCaption == null || normalizedCaption.isEmpty ? null : normalizedCaption,
        'audience': audience,
      },
      authMode: MebablAuthMode.user,
    );
    return SocialStory.fromJson(_readMap(response.data, 'story'));
  }

  /// Uploads a local image or video as Unlisted Project Media, waits for
  /// processing, and creates the story from its MediaAsset ID.
  Future<SocialStory> uploadAndCreateStory({
    required String filePath,
    String? fileName,
    String? caption,
    String audience = 'Followers',
    Duration processingTimeout = const Duration(minutes: 3),
    Duration pollInterval = const Duration(seconds: 2),
    MebablStorageUploadProgressCallback? onSendProgress,
    CancelToken? cancelToken,
  }) async {
    final uploaded = await mediaService.uploadFile(
      filePath: filePath,
      fileName: fileName,
      visibility: MebablMediaVisibility.unlisted,
      onSendProgress: onSendProgress,
      cancelToken: cancelToken,
    );
    try {
      final asset = await waitForMediaReady(
        uploaded.id,
        timeout: processingTimeout,
        pollInterval: pollInterval,
        cancelToken: cancelToken,
      );
      _validateStoryAsset(asset);
      return await createStory(
        mediaAssetId: asset.id,
        caption: caption,
        audience: audience,
      );
    } catch (_) {
      await _tryDeleteUnreferencedMedia(uploaded.id);
      rethrow;
    }
  }

  /// Uploads in-memory image/video bytes and creates a story after processing.
  Future<SocialStory> uploadAndCreateStoryBytes({
    required List<int> bytes,
    required String fileName,
    String? contentType,
    String? caption,
    String audience = 'Followers',
    Duration processingTimeout = const Duration(minutes: 3),
    Duration pollInterval = const Duration(seconds: 2),
    MebablStorageUploadProgressCallback? onSendProgress,
    CancelToken? cancelToken,
  }) async {
    final uploaded = await mediaService.uploadBytes(
      bytes: bytes,
      fileName: fileName,
      contentType: contentType,
      visibility: MebablMediaVisibility.unlisted,
      onSendProgress: onSendProgress,
      cancelToken: cancelToken,
    );
    try {
      final asset = await waitForMediaReady(
        uploaded.id,
        timeout: processingTimeout,
        pollInterval: pollInterval,
        cancelToken: cancelToken,
      );
      _validateStoryAsset(asset);
      return await createStory(
        mediaAssetId: asset.id,
        caption: caption,
        audience: audience,
      );
    } catch (_) {
      await _tryDeleteUnreferencedMedia(uploaded.id);
      rethrow;
    }
  }

  /// Gets a short-lived delivery URL for a story's Project MediaAsset.
  /// The backend checks the caller's story visibility before issuing the link.
  Future<MebablMediaDeliveryLink> createStoryDeliveryLink({
    required SocialStory story,
    MebablMediaVariantKind? variantKind,
    CancelToken? cancelToken,
  }) {
    return mediaService.createDeliveryLink(
      mediaId: _validateId(story.mediaAssetId, 'story.mediaAssetId'),
      variantKind: variantKind,
      cancelToken: cancelToken,
    );
  }

  Future<MebablMediaAsset> waitForMediaReady(
    String mediaAssetId, {
    Duration timeout = const Duration(minutes: 3),
    Duration pollInterval = const Duration(seconds: 2),
    CancelToken? cancelToken,
  }) async {
    if (timeout <= Duration.zero || pollInterval <= Duration.zero) {
      throw ArgumentError('Media processing timeout and poll interval must be positive.');
    }
    final id = _validateId(mediaAssetId, 'mediaAssetId');
    final stopwatch = Stopwatch()..start();
    while (true) {
      final asset = await mediaService.getMedia(
        mediaId: id,
        cancelToken: cancelToken,
      );
      if (asset.status == MebablMediaProcessingStatus.ready) return asset;
      if (asset.status == MebablMediaProcessingStatus.failed ||
          asset.status == MebablMediaProcessingStatus.rejected ||
          asset.status == MebablMediaProcessingStatus.deletionPending) {
        throw StateError(asset.failureMessage ?? 'Story media processing did not complete.');
      }
      if (stopwatch.elapsed >= timeout) {
        throw TimeoutException('Story media processing did not finish before the timeout.');
      }
      await Future<void>.delayed(pollInterval);
    }
  }

  void _validateStoryAsset(MebablMediaAsset asset) {
    if (asset.kind != MebablMediaKind.image && asset.kind != MebablMediaKind.video) {
      throw ArgumentError('Stories support image and video MediaAssets only.');
    }
    if (asset.visibility != MebablMediaVisibility.unlisted) {
      throw ArgumentError('Story media must use Unlisted visibility.');
    }
    if (asset.originalSizeBytes > maximumMediaBytes) {
      throw ArgumentError('Story media cannot exceed 100 MiB.');
    }
    if (asset.kind == MebablMediaKind.video &&
        (asset.durationMilliseconds == null ||
         asset.durationMilliseconds! > maximumVideoDurationMilliseconds)) {
      throw ArgumentError('Story video must be no longer than 60 seconds.');
    }
  }

  Future<void> _tryDeleteUnreferencedMedia(String mediaAssetId) async {
    try {
      await mediaService.deleteMedia(mediaId: mediaAssetId);
    } catch (_) {
      // A story may have been committed before a network failure; the backend
      // reference guard prevents deletion of media still in use.
    }
  }

  Future<void> markViewed(String storyId) async {
    final id = _validateId(storyId, 'storyId');
    await core.http.post(
      '$basePath/$id/views',
      authMode: MebablAuthMode.user,
    );
  }

  Future<void> react(String storyId, {String type = 'Love'}) async {
    final id = _validateId(storyId, 'storyId');
    const allowed = {'Like', 'Love', 'Laugh', 'Wow', 'Sad', 'Angry'};
    if (!allowed.contains(type)) throw ArgumentError.value(type, 'type');
    await core.http.post(
      '$basePath/$id/reactions',
      data: {'type': type},
      authMode: MebablAuthMode.user,
    );
  }

  Future<void> removeReaction(String storyId) async {
    final id = _validateId(storyId, 'storyId');
    await core.http.delete(
      '$basePath/$id/reactions',
      authMode: MebablAuthMode.user,
    );
  }

  Future<List<SocialStoryViewer>> getViewers(
    String storyId, {
    int page = 1,
    int pageSize = 30,
  }) async {
    final id = _validateId(storyId, 'storyId');
    _validatePage(page, pageSize);
    final response = await core.http.get<dynamic>(
      '$basePath/$id/viewers',
      queryParameters: {'page': page, 'pageSize': pageSize},
      authMode: MebablAuthMode.user,
    );
    return _readList(response.data, 'story viewers')
        .map(SocialStoryViewer.fromJson)
        .toList(growable: false);
  }

  Future<void> deleteStory(String storyId) async {
    final id = _validateId(storyId, 'storyId');
    await core.http.delete(
      '$basePath/$id',
      authMode: MebablAuthMode.user,
    );
  }

  static String _validateId(String value, String name) {
    final id = value.trim();
    if (!RegExp(r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$').hasMatch(id)) {
      throw ArgumentError.value(value, name, 'A valid GUID is required.');
    }
    return id;
  }

  static void _validatePage(int page, int pageSize) {
    if (page < 1 || pageSize < 1 || pageSize > maximumPageSize) {
      throw ArgumentError('Invalid pagination.');
    }
  }

  static Map<String, dynamic> _readMap(Object? value, String label) {
    Object? result = value;
    if (result is Map && result['data'] is Map) result = result['data'];
    if (result is Map<String, dynamic>) return result;
    if (result is Map) return Map<String, dynamic>.from(result);
    throw FormatException('The $label response is invalid.');
  }

  static List<Map<String, dynamic>> _readList(Object? value, String label) {
    Object? result = value;
    if (result is Map) result = result['items'] ?? result['data'] ?? result['results'];
    if (result is! List) throw FormatException('The $label response is invalid.');
    return result.whereType<Map>().map((item) => Map<String, dynamic>.from(item)).toList(growable: false);
  }
}
