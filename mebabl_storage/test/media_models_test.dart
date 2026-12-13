import 'package:flutter_test/flutter_test.dart';
import 'package:mebabl_storage/mebabl_storage.dart';

void main() {
  group('MebablMediaAsset', () {
    test('parses the upload response without storage-provider internals', () {
      final asset = MebablMediaAsset.fromJson({
        'id': '7b59b90e-3b8e-4c3b-b42f-e9d1e06c9124',
        'kind': 1,
        'visibility': 1,
        'status': 3,
        'originalFileName': 'product.webp',
        'originalContentType': 'image/webp',
        'originalSizeBytes': 4096,
        'sha256Hash': 'abc123',
        'createdAt': '2026-12-08T10:00:00Z',
        'storageProviderKey': 'local',
        'originalStorageKey': 'private/provider/key',
      });

      expect(asset.kind, MebablMediaKind.image);
      expect(asset.visibility, MebablMediaVisibility.private);
      expect(asset.status, MebablMediaProcessingStatus.queued);
      expect(asset.originalFileName, 'product.webp');
      expect(asset.originalSizeBytes, 4096);
      expect(asset.isReady, isFalse);
      expect(asset.variants, isEmpty);
    });

    test('parses the details response and media variants', () {
      final asset = MebablMediaAsset.fromJson({
        'id': '7b59b90e-3b8e-4c3b-b42f-e9d1e06c9124',
        'kind': 'Image',
        'visibility': 'Public',
        'status': 'Ready',
        'originalFileName': 'photo.jpg',
        'originalContentType': 'image/jpeg',
        'originalSizeBytes': 8192,
        'width': 1600,
        'height': 1200,
        'durationMilliseconds': null,
        'createdAt': '2026-12-08T10:00:00Z',
        'originalContentUrl': '/api/sdk/media/asset/content',
        'variants': [
          {
            'kind': 11,
            'contentType': 'image/webp',
            'extension': 'webp',
            'sizeBytes': 2048,
            'width': 800,
            'height': 600,
            'contentUrl': '/api/sdk/media/asset/variants/11/content',
          },
        ],
      });

      expect(asset.isReady, isTrue);
      expect(asset.kind, MebablMediaKind.image);
      expect(asset.visibility, MebablMediaVisibility.public);
      expect(asset.variants.single.kind, MebablMediaVariantKind.imageMedium);
      expect(asset.variants.single.width, 800);
    });

    test(
      'resolves original and variant content URLs through the supplied resolver',
      () {
        final asset = MebablMediaAsset.fromJson({
          'id': '7b59b90e-3b8e-4c3b-b42f-e9d1e06c9124',
          'kind': 1,
          'visibility': 1,
          'status': 5,
          'originalFileName': 'photo.jpg',
          'originalContentType': 'image/jpeg',
          'originalSizeBytes': 8192,
          'createdAt': '2026-12-08T10:00:00Z',
          'originalContentUrl': '/api/sdk/media/asset/content',
          'variants': [
            {
              'kind': 11,
              'contentType': 'image/webp',
              'extension': 'webp',
              'sizeBytes': 2048,
              'contentUrl': '/api/sdk/media/asset/variants/11/content',
            },
          ],
        }, resolveUrl: (value) => 'https://api.example.test$value');

        expect(
          asset.originalContentUrl,
          'https://api.example.test/api/sdk/media/asset/content',
        );
        expect(
          asset.variants.single.contentUrl,
          'https://api.example.test/api/sdk/media/asset/variants/11/content',
        );
      },
    );

    test('parses a paged media library response', () {
      final page = MebablMediaAssetPage.fromJson({
        'page': 2,
        'pageSize': 1,
        'totalCount': 3,
        'totalPages': 3,
        'items': [
          {
            'id': '7b59b90e-3b8e-4c3b-b42f-e9d1e06c9124',
            'kind': 2,
            'visibility': 1,
            'status': 5,
            'originalFileName': 'clip.mp4',
            'originalContentType': 'video/mp4',
            'originalSizeBytes': 12000,
            'createdAt': '2026-12-08T10:00:00Z',
            'variants': [],
          },
        ],
      });

      expect(page.page, 2);
      expect(page.totalCount, 3);
      expect(page.totalPages, 3);
      expect(page.items.single.kind, MebablMediaKind.video);
    });

    test('rejects an invalid page size when totalPages is omitted', () {
      expect(
        () => MebablMediaAssetPage.fromJson({
          'page': 1,
          'pageSize': 0,
          'totalCount': 4,
          'items': [],
        }),
        throwsFormatException,
      );
    });

    test('accepts backend PascalCase JSON and enum names', () {
      final asset = MebablMediaAsset.fromJson({
        'Id': '7b59b90e-3b8e-4c3b-b42f-e9d1e06c9124',
        'Kind': 'Video',
        'Visibility': 'Private',
        'Status': 'Processing',
        'OriginalFileName': 'clip.mp4',
        'OriginalContentType': 'video/mp4',
        'OriginalSizeBytes': 2048,
        'CreatedAt': '2026-12-08T10:00:00Z',
        'Variants': [],
      });

      expect(asset.kind, MebablMediaKind.video);
      expect(asset.status, MebablMediaProcessingStatus.processing);
      expect(asset.visibility, MebablMediaVisibility.private);
    });

    test('rejects media kinds that the backend does not support', () {
      expect(() => MebablMediaKind.fromJson(3), throwsFormatException);
      expect(() => MebablMediaKind.fromJson(4), throwsFormatException);
    });

    test('rejects unknown persisted enum values', () {
      expect(
        () => MebablMediaProcessingStatus.fromJson(999),
        throwsFormatException,
      );
    });
  });
}
