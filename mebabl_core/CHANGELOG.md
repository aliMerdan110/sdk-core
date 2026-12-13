## 1.6.1

- Align request scope with the backend trust model: Project and Application identity come from validated JWT claims, not client-supplied headers.
- Strip caller-supplied and inherited Authorization headers from API requests before applying the explicit `MebablAuthMode` policy.
- Keep `X-Request-ID` correlation on the configured API origin only; do not send scope headers to API or external origins.

## 1.6.0

- Exposed `getValidUserAccessToken()` so realtime transports use the same refresh-aware token provider as Core HTTP requests.
- Preserve the provider callback registered by `mebabl_auth` and clear it when the User auth interceptor is removed.

## 1.5.1

- Added upload-progress support to the shared multipart HTTP method so service SDKs can keep using Core authentication and error normalization.
- Exposed `toMebablException` for normalizing failures from isolated HTTP transports with the same request ID and validation-error contract.
- Added JSON error-body decoding for UTF-8 byte responses returned by signed media/CDN requests.

## 1.5.0

- Added per-request `X-Request-ID` correlation for requests sent to the configured Babilo API origin only.
- Added `MebablHttpClient.resolveUrl` for resolving API-relative media/content URLs while preserving absolute HTTP(S) signed URLs and rejecting unsafe schemes/network-path references.
- Normalized API error parsing across legacy `message`/`error`, RFC-style `detail`/`title`, stable server error codes, request IDs, and field validation errors.
- Extended `MebablException` with `serverCode`, `requestId`, and `validationErrors` while preserving existing transport `code` behavior.

## 1.4.1

- Prevented Application and User bearer tokens from being attached to requests outside the configured API origin.
- Scoped `X-Application-Id` and `X-Platform-Id` headers to Babilo API requests so signed storage/CDN requests do not receive them.
- Added API-origin request context checks for authentication interceptors.

## 1.4.0

- Namespaced user and public Application token storage by Application/platform to prevent cross-Application session collisions.
- Clarified Project Account identity versus ApplicationUser projection boundaries.

## 1.1.2

* Initial release of Mebabl Core SDK, featuring configuration handling, secure token storage, and robust HTTP client with auth interception.
