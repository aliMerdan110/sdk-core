import 'dart:async';

import 'package:dio/dio.dart';
import 'package:mebabl_core/mebabl_core.dart';
import 'package:mebabl_storage/mebabl_storage.dart';

import '../models/social_story.dart';
import '../models/social_story_group.dart';
import '../models/social_story_pages.dart';

/// Authenticated Project/Account Stories client sharing the Project Media service.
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

  /// Reads a stable cursor page of Account story groups in the current Project.
  Future<SocialStoryFeedPage> getFeed({String? cursor, int limit = 20}) async {
    _validateLimit(limit);
    final response = await core.http.get<dynamic>(
      '$basePath/feed',
      queryParameters: {
        if (cursor != null && cursor.isNotEmpty) 'cursor': cursor,
        'limit': limit,
      },
      authMode: MebablAuthMode.user,
    );
    return SocialStoryFeedPage.fromJson(_readMap(response.data, 'story feed page'));
  }

  /// Reads active stories for a canonical Account in the current Project.
  Future<SocialStoryGroup?> getAccountStories(String accountId) async {
    final id = _validateId(accountId, 'accountId');
    try {
      final response = await core.http.get<dynamic>(
        '$basePath/accounts/$id',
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
    final normalizedCaption = _validateStoryRequest(caption: caption, audience: audience);
    final response = await core.http.post<dynamic>(
      basePath,
      data: {
        'mediaAssetId': id,
        'caption': normalizedCaption,
        'audience': audience,
      },
      authMode: MebablAuthMode.user,
    );
    return SocialStory.fromJson(_readMap(response.data, 'story'));
  }

  /// Uploads an image/video as Unlisted Project Media, waits for processing,
  /// then creates the Project-owned story from the resulting MediaAsset ID.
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
    if (filePath.trim().isEmpty) {
      throw ArgumentError.value(filePath, 'filePath', 'A file path is required.');
    }
    _validateStoryRequest(caption: caption, audience: audience);
    _validateProcessingOptions(processingTimeout, pollInterval);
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
    if (bytes.isEmpty || bytes.length > maximumMediaBytes) {
      throw ArgumentError.value(
        bytes.length,
        'bytes',
        'Story media must contain between 1 byte and 100 MiB.',
      );
    }
    if (fileName.trim().isEmpty) {
      throw ArgumentError.value(fileName, 'fileName', 'A file name is required.');
    }
    _validateStoryRequest(caption: caption, audience: audience);
    _validateProcessingOptions(processingTimeout, pollInterval);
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

  /// Gets a short-lived delivery URL. The backend enforces Project Story
  /// visibility (including follower, mute, and Account block rules) before issue.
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
    _validateProcessingOptions(timeout, pollInterval);
    final id = _validateId(mediaAssetId, 'mediaAssetId');
    final stopwatch = Stopwatch()..start();
    while (true) {
      final asset = await mediaService.getMedia(mediaId: id, cancelToken: cancelToken);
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

  static String? _validateStoryRequest({
    required String? caption,
    required String audience,
  }) {
    final normalizedCaption = caption?.trim();
    if (normalizedCaption != null &&
        normalizedCaption.length > maximumCaptionLength) {
      throw ArgumentError.value(
        caption,
        'caption',
        'Caption cannot exceed $maximumCaptionLength characters.',
      );
    }
    if (audience != 'Followers' && audience != 'Public') {
      throw ArgumentError.value(
        audience,
        'audience',
        'Audience must be Followers or Public.',
      );
    }
    return normalizedCaption == null || normalizedCaption.isEmpty
        ? null
        : normalizedCaption;
  }

  static void _validateProcessingOptions(
    Duration timeout,
    Duration pollInterval,
  ) {
    if (timeout <= Duration.zero || pollInterval <= Duration.zero) {
      throw ArgumentError(
        'Media processing timeout and poll interval must be positive.',
      );
    }
  }

  void _validateStoryAsset(MebablMediaAsset asset) {
    if (asset.kind != MebablMediaKind.image &&
        asset.kind != MebablMediaKind.video) {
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
      // A story may have committed before a transport failure. The backend
      // reference guard prevents deletion of media still used by active content.
    }
  }

  Future<void> markViewed(String storyId) async {
    final id = _validateId(storyId, 'storyId');
    await core.http.post('$basePath/$id/views', authMode: MebablAuthMode.user);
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
    await core.http.delete('$basePath/$id/reactions', authMode: MebablAuthMode.user);
  }

  Future<SocialStoryViewerPage> getViewers(
    String storyId, {
    String? cursor,
    int limit = 30,
  }) async {
    final id = _validateId(storyId, 'storyId');
    _validateLimit(limit);
    final response = await core.http.get<dynamic>(
      '$basePath/$id/viewers',
      queryParameters: {
        if (cursor != null && cursor.isNotEmpty) 'cursor': cursor,
        'limit': limit,
      },
      authMode: MebablAuthMode.user,
    );
    return SocialStoryViewerPage.fromJson(
      _readMap(response.data, 'story viewer page'),
    );
  }

  Future<void> deleteStory(String storyId) async {
    final id = _validateId(storyId, 'storyId');
    await core.http.delete('$basePath/$id', authMode: MebablAuthMode.user);
  }

  static String _validateId(String value, String name) {
    final id = value.trim();
    if (!RegExp(
      r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
    ).hasMatch(id)) {
      throw ArgumentError.value(value, name, 'A valid GUID is required.');
    }
    return id;
  }

  static void _validateLimit(int limit) {
    if (limit < 1 || limit > maximumPageSize) {
      throw ArgumentError('Limit must be between 1 and $maximumPageSize.');
    }
  }

  static Map<String, dynamic> _readMap(Object? value, String label) {
    Object? result = value;
    if (result is Map && result['data'] is Map) result = result['data'];
    if (result is Map<String, dynamic>) return result;
    if (result is Map) return Map<String, dynamic>.from(result);
    throw FormatException('The $label response is invalid.');
  }
}
