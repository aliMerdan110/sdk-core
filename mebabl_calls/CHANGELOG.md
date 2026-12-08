# Changelog

## 1.2.0

- Updated the Chat dependency to `mebabl_chat: ^2.0.0`.
- Reuses the Chat package's shared authenticated RealtimeHub connection; call media remains ephemeral WebRTC and is not stored as files.


## 1.1.0

- Added authenticated call history and detail access.
- Added SignalR call lifecycle and WebRTC SDP/ICE signaling integration.
- Added direct and small-group peer-mesh calls.
- Added microphone/camera controls, remote stream access and quality reporting.
- Restore call SignalR group membership after transport reconnect via the backend `RejoinCall` hub method.
- Refresh authoritative call state after reconnect and release local media when the server call ended while disconnected.
- Prevent one invitee's expiration or another call's participant-left event from tearing down the current call.
- Support streamless Unified Plan tracks and dispose remote streams/peer resources when participants leave.
- Add camera switching, speakerphone routing and call DTO contract tests.
- Enforce an SDK-side mesh limit of 8 participants including the caller.
- Constrain `flutter_webrtc` to the tested API-compatible 1.6.x line until 1.7.x receives a local compatibility build.
