# mebabl_storage

Flutter SDK for the unified **Project Media** service in Babilo Platform.

The package uploads and manages shared `MediaAsset` records. Each asset belongs
to a Project and can be referenced by multiple Project applications and
resource modules. Commerce, profiles, content, stories, and chat store the
`mediaAssetId`; they do not upload duplicate copies of the same file.

This SDK does not expose the legacy `StoredFile` / Storage V2 object API. The
backend remains responsible for bucket selection, physical storage keys,
security-rule evaluation, processing, variants, delivery authorization, and
physical cleanup.

## Requirements

- Flutter `>=3.32.0`
- Dart `>=3.8.1 <4.0.0`
- `mebabl_core: ^1.6.1`
- Babilo Platform API with Project Media Project Media API and the Phase 53.1 Core transport contract deployed

## Initialize

Initialize Core and the authentication provider once, then construct the
service:

```dart
import 'package:mebabl_core/mebabl_core.dart';
import 'package:mebabl_storage/mebabl_storage.dart';

final core = await MebablCore.initialize();
final media = MebablMediaService(core: core);
```

`MebablMediaService` is the preferred semantic name. `MebablStorageService`
remains available for source compatibility; both use the same unified Media
implementation and lifecycle.

## Upload

```dart
final asset = await media.uploadFile(
  filePath: selectedFile.path,
  visibility: MebablMediaVisibility.private,
  onSendProgress: (sent, total) {
    final progress = total == 0 ? 0.0 : sent / total;
  },
);

// Keep this ID as the resource reference. Do not store a provider key or URL.
final mediaAssetId = asset.id;
```

Upload bytes directly when the picker returns an in-memory file:

```dart
final asset = await media.uploadBytes(
  bytes: pickedBytes,
  fileName: 'product-image.webp',
  visibility: MebablMediaVisibility.private,
);
```

The upload response normally starts in `queued` state. Processing is
asynchronous; use `getMedia(mediaId: asset.id)` until `status` is `ready`,
`failed`, or `rejected`. Server limits vary by media kind; the absolute request
limit is 512 MiB and the backend is authoritative.

## Reuse and detach

Upload an asset once and use its `id` wherever a Project module accepts a
`mediaAssetId`. The same asset may be referenced by more than one supported resource, subject
to Project Account ownership, that module's validation, and its permissions.

This package deliberately has no generic detach operation. Removing or
restoring a product image, post attachment, profile image, or chat attachment
belongs to the owning module SDK and is integrated in that module's Phase 8
step. Detaching a link must not delete the shared MediaAsset.

## Library and metadata

```dart
final page = await media.listMedia(
  page: 1,
  pageSize: 24,
  kind: MebablMediaKind.image,
  status: MebablMediaProcessingStatus.ready,
);

final details = await media.getMedia(mediaId: mediaAssetId);
final variants = details.variants;
```

`originalContentUrl` and variant `contentUrl` values are resolved to absolute,
validated HTTP(S) URLs. They identify backend content routes; for protected
content, request a short-lived delivery link before fetching or displaying it.

The library is scoped to the authenticated user's Project. The SDK models only
public media metadata; physical storage keys and provider internals are never
exposed.

## Display and delivery

Request a short-lived delivery link for the original asset:

```dart
final delivery = await media.createDeliveryLink(mediaId: mediaAssetId);
final imageUrl = delivery.url;
```

Or request a generated variant:

```dart
final preview = await media.createDeliveryLink(
  mediaId: mediaAssetId,
  variantKind: MebablMediaVariantKind.imageMedium,
);
```

For HLS playback:

```dart
final hls = await media.createDeliveryLink(
  mediaId: videoMediaAssetId,
  variantKind: MebablMediaVariantKind.hlsMasterPlaylist,
);
```

Delivery links are short-lived bearer capabilities. Do not persist them, log
them, or expose them in analytics. Request a fresh link when needed. The SDK
uses an isolated HTTP client for the returned delivery URL so Core's
application/user authorization headers are not forwarded to a CDN host.

For content that is intentionally public under Project Media Security Rules,
request the link with the Public Application JWT:

```dart
import 'package:mebabl_core/mebabl_core.dart';

final publicDelivery = await media.createDeliveryLink(
  mediaId: publicMediaAssetId,
  authMode: MebablAuthMode.application,
);
```

Private/user-owned media should use the default `MebablAuthMode.user`. The
backend does not issue a delivery ticket to an anonymous request; it requires
either a User JWT or a valid Public Application JWT. The old
`authenticated: false` parameter remains temporarily supported and now maps
to `MebablAuthMode.application` rather than an anonymous request.

For in-memory downloads:

```dart
final bytes = await media.downloadBytes(mediaId: mediaAssetId);
```

For large assets, stream instead of buffering:

```dart
final response = await media.openRead(mediaId: mediaAssetId);
await for (final chunk in response.stream) {
  // Write or process each chunk.
}
```

Call `media.dispose()` when the service is no longer used. It closes only the
isolated delivery client; it does not close the Core SDK client.

## Visibility

```dart
await media.changeVisibility(
  mediaId: mediaAssetId,
  visibility: MebablMediaVisibility.public,
);
```

Visibility does not bypass Storage Security Rules or parent-resource access
checks. The backend authorizes each delivery request.

## Deletion

```dart
await media.deleteMedia(mediaId: mediaAssetId);
```

Deleting the MediaAsset is separate from detaching it from a resource. The
backend rejects deletion when protected resource references remain. Remove the
reference through the owning module first. Deletion removes the original and
generated objects; provider cleanup is server-managed. Never delete a physical
object or manufacture a storage key from the client.

## API surface

| SDK method | Backend route |
|---|---|
| `uploadFile`, `uploadBytes` | `POST /api/sdk/media/upload` |
| `listMedia` | `GET /api/sdk/media` |
| `getMedia` | `GET /api/sdk/media/{mediaId}` |
| `changeVisibility` | `PATCH /api/sdk/media/{mediaId}/visibility` |
| `createDeliveryLink` | `GET /api/sdk/media/{mediaId}/delivery-link` |
| `downloadBytes`, `openRead` | Delivery URL returned by `delivery-link` |
| `deleteMedia` | `DELETE /api/sdk/media/{mediaId}` |

All library and mutation operations use the Application User JWT. Delivery-link
requests use the User JWT by default. Public delivery-link requests use
`MebablAuthMode.application` and are still subject to public Storage Rules and
parent-resource access checks.
