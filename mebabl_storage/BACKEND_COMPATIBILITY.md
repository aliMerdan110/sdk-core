# Backend compatibility — Project Media

This package exposes only the unified Project Media API. It does not expose
legacy `/api/sdk/storage` or `StoredFile` operations.

## SDK operations

| SDK operation | Backend route | Authentication / contract |
|---|---|---|
| `uploadFile`, `uploadBytes` | `POST /api/sdk/media/upload` | Application User JWT; multipart fields `file`, `visibility` |
| `listMedia` | `GET /api/sdk/media` | Application User JWT; `page`, `pageSize`, `kind`, `status`, `visibility` |
| `getMedia` | `GET /api/sdk/media/{mediaId}` | Application User JWT |
| `changeVisibility` | `PATCH /api/sdk/media/{mediaId}/visibility` | Application User JWT; JSON `visibility` enum |
| `createDeliveryLink` | `GET /api/sdk/media/{mediaId}/delivery-link` | User JWT or Public Application JWT; optional `variantKind` |
| `downloadBytes`, `openRead` | URL returned by `delivery-link` | Separate delivery client; never forwards Core credentials |
| `deleteMedia` | `DELETE /api/sdk/media/{mediaId}` | Application User JWT; server controls deletion and reference conflicts |

## Backend verification gate

The backend controller source available during this package review confirms the
upload, library, details, visibility, delete, original-content, variant-content,
and HLS routes. That controller source does **not** contain the
`GET /api/sdk/media/{mediaId}/delivery-link` action, although the current SDK
contract and response model depend on it.

Therefore the delivery-link route and its response DTO must be verified against
the currently deployed backend source before this package can be declared
runtime-compatible. Do not replace this flow with direct public access to
private media content. The backend must issue short-lived, authorized delivery
capabilities and enforce Media/Storage Rules and parent-resource access.

## Lifecycle and ownership

- The backend selects the active Project default bucket and generates physical
  storage keys. The SDK never supplies bucket IDs, provider names, or object keys.
- Upload processing is asynchronous. The SDK reads server-reported processing
  status and generated variants; it does not infer readiness from upload success.
- Modules attach a MediaAsset by ID. Removing a resource attachment is owned by
  that resource's SDK and is separate from deleting the shared MediaAsset.
- The backend is the authorization boundary. Client-side file-size, filename,
  and MIME checks are usability guards only; the server must inspect signatures,
  enforce media-kind limits, and authorize every operation.
- Media metadata must not expose provider credentials or physical storage keys.

## Core transport

All API-origin requests use `MebablHttpClient` with an explicit authentication
mode. Upload progress is forwarded through Core's multipart API. Delivery
content is fetched through an isolated Dio client; Authorization, cookies,
application/platform context, and request-correlation headers are removed
before each delivery request.
