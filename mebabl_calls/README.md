# mebabl_calls

Flutter SDK for authenticated one-to-one and group audio/video calls. Call
signaling uses the shared Chat RealtimeHub connection; live audio/video media
flows over WebRTC and is not uploaded as stored files.

## Requirements

- Dart `>=3.8.1 <4.0.0`
- Flutter `>=3.32.0`
- `mebabl_core: ^1.4.0`
- `mebabl_chat: ^2.0.0`
- `flutter_webrtc: >=1.6.3 <1.7.0`

## Initialize

Create one shared Chat Realtime client and pass it to Calls:

```dart
final chatRealtime = MebablChatRealtimeClient(
  core: core,
  getAccessToken: () => core.tokenStorage.getAccessToken(),
);

final calls = MebablCallsService(core: core);
final callClient = MebablCallClient(
  calls: calls,
  realtime: chatRealtime,
  currentUserId: currentUserId,
);
```

Connect and use `startCall`, `startGroupCall`, `acceptCall`, `declineCall`,
`endCall`, `leaveCall`, and media controls. Call history is read through
`MebablCallsService`.

The host application owns the shared Chat Realtime client and should dispose
it once, after all Chat and Calls clients stop using it.

## Media lifecycle

Audio/video call tracks are ephemeral WebRTC streams. The Calls SDK does not create a separate media upload path or persist raw
WebRTC streams as media assets. If a future product feature adds call recording, it
should upload the completed recording through `mebabl_storage` and reference
the resulting Project MediaAsset.

## Backend

- Call history: `/api/sdk/calls`
- Call signaling and lifecycle: authenticated `/hubs/realtime`
- Realtime event names are shared with `mebabl_chat`.

The backend remains authoritative for call permissions, participants, policy,
quality reporting, signaling, and lifecycle.
