## 4.1.1

- Updated `mebabl_storage` to `^2.3.0`, including backend-aligned Audio and File MediaAsset kinds.
- Exposed optional `contentType` on file and voice uploads so WebM audio can be distinguished from WebM video.
- Fixed flow-control brace lints in the Chat service and JSON helpers.
- Retained opaque cursor forwarding and positive sequence validation.

# Changelog

## 4.1.0

- Align `mebabl_core` and `mebabl_storage` with the accepted SDK releases.
- Require Dart 3.9.2 and Flutter 3.35.0.
- Preserve opaque inbox cursors exactly as returned by the backend.
- Validate sequence cursors consistently for thread and message-search requests.


## 4.0.0

- Breaking identity migration: Chat participant, sender, reader, reactor, blocker,
  and pin identities now use canonical Project `Account` IDs.
- Conversation creation now uses `participantAccountIds`.
- Privacy and block routes use `/accounts/{accountId}/block`.
- Removed Social post-share APIs and payload models from Chat.
- Removed historical attachment compatibility: `mediaAssetId` is required.
- Message edit uses `PATCH` consistently with the backend contract.
- Chat retention and data ownership are Project-scoped.

## 3.0.1

- Previous Application User-scoped Chat API contract.
