# Changelog

## 2.0.1

- Replaced nullable conditional map entries with Dart null-aware map values.

## 2.0.0

- Replaced Chat attachment `StoredFileId` with unified Project `MediaAssetId`.
- Added shared `mebabl_storage` integration and secure delivery-link access.
- Added upload-and-attach and upload-and-send-voice helpers with processing checks.
- Updated attachment parsing and voice-message response mapping to the Phase 43–47 backend contract.
- Removed legacy StoredFile/Storage V2 client contract.
