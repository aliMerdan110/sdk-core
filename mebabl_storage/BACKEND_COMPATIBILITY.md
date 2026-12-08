# Backend compatibility — Project Media

This package targets the unified Project Media API in backend phases 43–47.
It intentionally does not use the legacy `/api/sdk/storage` `StoredFile`
endpoints.

| SDK operation | Backend route | Auth / behavior |
|---|---|---|
| `uploadFile`, `uploadBytes` | `POST /api/sdk/media/upload` | Application User; multipart fields `file`, `visibility` |
| `listMedia` | `GET /api/sdk/media` | Application User; page, pageSize, kind, status, visibility |
| `getMedia` | `GET /api/sdk/media/{mediaId}` | Application User |
| `changeVisibility` | `PATCH /api/sdk/media/{mediaId}/visibility` | Application User; JSON enum value |
| `createDeliveryLink` | `GET /api/sdk/media/{mediaId}/delivery-link` | User or valid public Application token; optional variantKind |
| content delivery | `GET /api/sdk/media/{mediaId}/content` and variant/HLS routes | Anonymous delivery with short-lived server ticket |
| `deleteMedia` | `DELETE /api/sdk/media/{mediaId}` | Application User; conflicts while protected references remain |

## Lifecycle contract

- The backend selects the active Project default bucket.
- The backend generates the canonical Project storage namespace and opaque keys.
- The asset upload response contains safe metadata only; the SDK does not consume
  provider keys or storage keys.
- Media processing is asynchronous. `Queued`, `Processing`, `Ready`, `Failed`,
  and `Rejected` are represented as stable enum values.
- Originals and generated variants share one `MediaAsset` identity.
- Modules attach an asset by `mediaAssetId`; a resource detach does not mean
  deleting the shared asset. Resource-specific detach/restore APIs are owned by
  the Commerce, Social, Profile, and Chat SDK integration steps.
- The SDK does not expose Project Console administration or cleanup scheduling.
- The SDK obtains delivery URLs from the backend. Tickets are time-limited and
  the CDN/API delivery host is fetched without forwarding Core authorization headers.

The backend enforces media-kind limits and inspects content signatures. Client
validation is only an early guard and is not an authorization or trust boundary.
