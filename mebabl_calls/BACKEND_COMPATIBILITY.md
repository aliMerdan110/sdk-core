# Backend compatibility — Project/Account Calls

This SDK targets the Project-scoped Calls contract after
`Phase55ProjectScopedCallsIdentity`.

## Ownership and identity

- `CallSession.ProjectId` is the data ownership boundary.
- `CallSession.InitiatorAccountId` identifies the canonical caller.
- `CallParticipant.AccountId` identifies each participant.
- Call history and call signaling are shared across every client application
  belonging to the same Project.
- `ApplicationId` and `ApplicationUserId` remain transport/session projection
  claims only. They are not Call ownership keys and are not accepted as
  participant identifiers by Calls methods.

## REST

| SDK operation | Backend route | Authentication |
|---|---|---|
| `getHistory` | `GET /api/sdk/calls?cursor={cursor}&limit={limit}` | Project Account JWT |
| `getCall` | `GET /api/sdk/calls/{callId}` | Project Account JWT |

History response:

```json
{
  "items": [],
  "hasMore": false,
  "nextCursor": null
}
```

The cursor is opaque to the SDK and is forwarded byte-for-byte without trimming or normalization. The backend orders by `StartedAtUtc DESC,
Id DESC` and validates the Project Account's participation before returning
history.

Session detail contains `initiatorAccountId` and participant `accountId`
fields. No application-user IDs are exposed by the Calls contract.

Project management session and quality-history lists use the same `items`,
`hasMore`, and `nextCursor` cursor contract; offset-based paging is removed.

## Shared RealtimeHub methods

The Calls client invokes these methods over the existing authenticated
`/hubs/realtime` connection:

- `StartCall(conversationId, callType)`
- `StartGroupCall(conversationId, callType, participantAccountIds)`
- `AcceptCall(callId)`
- `DeclineCall(callId)`
- `CancelCall(callId)`
- `EndCall(callId)`
- `LeaveCall(callId)`
- `RejoinCall(callId)`
- `RelayCallSignal(callId, toAccountId, signalType, payload)`
- `UpdateCallMediaState(callId, isAudioEnabled, isVideoEnabled)`
- `ReportCallQuality(callId, roundTripTimeMs, jitterMs, packetLossPercent)`

The backend verifies canonical Account membership in the Project conversation
and revalidates the application device/session lease for each invocation.
Application-specific presence sessions are only used to route events to live
connections; presence from every active application in the Project is
considered for a target Account.

## Realtime events

The shared Chat Realtime client forwards these server events:

- `incomingCall`
- `callParticipantJoined`
- `callInvitationExpired`
- `callParticipantDeclined`
- `callEnded`
- `callSignal`
- `callParticipantLeft`
- `callMediaStateChanged`

Participant fields use `accountId`, `callerAccountId`, `fromAccountId`, and
`toAccountId`. The Chat client also emits `connectionReconnected`; Calls
revalidates the server call and invokes `RejoinCall` before rebuilding peer
connections. On an `incomingCall` event, the Calls client automatically joins
the shared Project conversation group so it receives expiry and lifecycle
events before acceptance.

## Media ownership

Live WebRTC audio/video is transient and is not uploaded to Storage. A future
recording feature must upload the completed recording through the Project
media service and persist only the resulting Project `MediaAssetId`.

## Required package versions

- `mebabl_core: ^1.6.1`
- `mebabl_chat: ^4.1.1`
- `flutter_webrtc: >=1.6.3 <1.7.0`

Static contract review is recorded in `PHASE55_VALIDATION.md`. Run
`flutter analyze` and `flutter test` in the consuming Flutter environment.
