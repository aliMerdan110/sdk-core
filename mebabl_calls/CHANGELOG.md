## 2.1.4

- Publish the Calls SDK with `flutter_webrtc: ^1.8.0`.
- Align README and backend compatibility requirements with the actual package constraints (`mebabl_core ^1.6.2`, `mebabl_chat ^4.1.2`).
- No public Calls API or backend signaling contract changes.

## 2.1.2

- Fixes the `use_null_aware_elements` analyzer info in call-history query parameters.
- Preserves the existing behavior: omit `cursor` when null and pass it unchanged when present.

## 2.1.1

- Aligns the Chat dependency with `mebabl_chat ^4.1.1` and Project Media Audio support.
- Retains the authenticated RealtimeHub and WebRTC call signaling contract.

# Changelog

## 2.1.0

- Align `mebabl_core` with `^1.6.1` and shared Chat Realtime with `^4.1.0`.
- Raise the minimum supported Dart and Flutter SDK versions to 3.9.2 and 3.35.0.
- Preserve opaque call-history cursors exactly; no trimming or normalization is applied.
- Replace stale legacy User/offset paging tests with Project Account and cursor contract tests.


## 2.0.0

- Moved call ownership and participants to the canonical Project/Account model.
- Replaced `currentUserId`, `participantUserIds`, `userId`, and
  `initiatorUserId` with their Account-scoped equivalents.
- Updated the shared Realtime dependency to `mebabl_chat: ^4.0.0`.
- Replaced offset-based call history paging with opaque cursor pagination.
- Calls are now project-wide across client applications; application identity
  is used only for authenticated connection/session routing.
- Removed compatibility with the legacy Application/User call contract.

## 1.3.0

- Updated the shared Realtime dependency to `mebabl_chat: ^3.0.1`.
- Revalidated REST and SignalR contracts against the then-current backend.
- Kept live WebRTC media ephemeral; recording uploads belong to Project Media.
- Removed a duplicate model test suite and expanded typed call event accessors.
