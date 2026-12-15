# mebabl_calls

Flutter SDK for authenticated Project-scoped one-to-one and group audio/video
calls. Call ownership, participants, history, quotas and policies belong to the
Project. `AccountId` is the canonical participant identity shared by all
applications inside that Project. `ApplicationId` identifies only the client
application/device session used to establish the authenticated realtime
connection; it does not scope call data.

Call signaling uses the shared Chat RealtimeHub connection. Audio/video media
flows directly over WebRTC and is ephemeral; it is not uploaded to Storage.

## Requirements

- Dart `>=3.9.2 <4.0.0`
- Flutter `>=3.35.0`
- `mebabl_core: ^1.6.1`
- `mebabl_chat: ^4.1.1`
- `flutter_webrtc: >=1.6.3 <1.7.0`

## Initialize

Create one shared Chat Realtime client and pass it to Calls. Supply the
canonical `AccountId` from the authenticated Project session.

```dart
final chatRealtime = MebablChatRealtimeClient(
  core: core,
  getAccessToken: () => core.tokenStorage.getAccessToken(),
);

final calls = MebablCallsService(core: core);
final callClient = MebablCallClient(
  calls: calls,
  realtime: chatRealtime,
  currentAccountId: accountId,
);
```

Connect and use `startCall`, `startGroupCall`, `acceptCall`, `declineCall`,
`endCall`, `leaveCall`, and media controls. For group calls,
`participantAccountIds` contains the other canonical Project Account IDs;
the backend adds the caller and verifies every account's active membership in
the Project conversation.

Call history uses cursor pagination:

```dart
final firstPage = await calls.getHistory(limit: 30);
final nextPage = firstPage.hasMore
    ? await calls.getHistory(cursor: firstPage.nextCursor, limit: 30)
    : null;
```

The host application owns the shared Chat Realtime client and should dispose
it once, after all Chat and Calls clients stop using it. Use the same
authenticated Project Account session for both packages; do not create a
second SignalR connection for Calls. When an incoming call invitation arrives,
Calls automatically joins its Project conversation group so expiry and lifecycle
events are delivered even before the user accepts.

## Media lifecycle

Audio/video tracks are ephemeral WebRTC streams. Calls does not create a
separate media upload path or persist raw WebRTC streams as media assets. A
future recording feature should upload the completed recording through the
Project media service (`mebabl_storage`) and reference the resulting
`MediaAssetId`.

## Backend

- Identity and ownership migration: `20261212100000_Phase55ProjectScopedCallsIdentity`.
- Call history: `GET /api/sdk/calls` with `cursor` and `limit`.
- Call detail: `GET /api/sdk/calls/{callId}`.
- Call signaling and lifecycle: authenticated `/hubs/realtime`.
- Realtime call groups and events are Project-scoped and shared with Chat.
- Backend authorization is authoritative for Project membership, policy,
  participants, call lifecycle, signaling, quota and quality reporting.
