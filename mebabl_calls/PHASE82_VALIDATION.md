# Phase 8.2 — Calls SDK validation

- [x] Call history REST route matches `SdkCallsController`.
- [x] Call detail REST route and participant fields match `SdkCallsController`.
- [x] SignalR method names and argument order match `RealtimeHub`.
- [x] Reconnection flow uses backend `RejoinCall` and refreshes server state before rebuilding peer connections.
- [x] Call event names match the shared Chat Realtime event subscription.
- [x] Calls depends on `mebabl_chat: ^4.1.2`.
- [x] Live WebRTC media remains transient; no legacy Storage endpoint or parallel upload service is used.
- [x] Both model test files assert the canonical Account and cursor contracts; stale User/offset assertions are removed.

Static contract review only. Flutter analysis and tests must be run in the user's Flutter environment.
