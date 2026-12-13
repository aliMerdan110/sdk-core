## 2.2.0

- Aligned the package with `mebabl_core ^1.6.1`.
- Removed all remaining unexported legacy Storage V2 and `StoredFile` implementations.
- Removed duplicate legacy model/compatibility tests; Project Media is the only storage API surface.
- Kept shared MediaAsset ownership and attachment lifecycle in the owning resource SDKs.

## 2.1.0

- Updated the Core dependency to `^1.5.1` and routed API calls through Core's
  shared HTTP methods so authentication, request IDs, and error normalization
  use one implementation.
- Added the correct Public Application JWT mode for public delivery-link
  issuance. The legacy `authenticated: false` option now maps to application
  authentication rather than sending an anonymous request.
- Resolved original and variant content URLs through Core's validated HTTP(S)
  URL resolver.
- Preserved structured server error codes, request IDs, and validation errors
  through Core's normalized `MebablException` contract.
- Removed stale, unexported Storage V2 service and model source files and
  duplicate legacy test files from the package archive.

# Changelog

## 2.0.2

- Removed the remaining unexported Storage V2 service and StoredFile/object models.
- Removed duplicate legacy-named tests after retaining the Project Media test suite.
- Kept the public SDK surface exclusively on the Project Media API.

## 2.0.0

- Replaced legacy Storage V2 object operations with the unified Project Media API.
- Added upload, media library, media details, visibility, delivery-link, variant,
  streaming-download, and MediaAsset deletion operations.
- Added stable backend-aligned media kind, processing status, visibility, and
  variant enums.
- Removed duplicate legacy StoredFile models and service implementations.
- Kept attachment linking and unlinking in the owning resource SDKs; deleting a
  shared MediaAsset remains a separate guarded operation.

## 2.0.1

- Fixed public library directive ordering.
- Replaced legacy Storage V2 model tests with Project Media model and delivery-link tests.
- Removed stale references to `StorageFile`, `MebablStoredFile`, and `MebablStorageObjectPage`.
