# Changelog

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
