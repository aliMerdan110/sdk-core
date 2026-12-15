# Backend compatibility — mebabl_chat 4.1.1

This release targets the Project-owned Chat API at `/api/sdk/chat`, the shared
SignalR hub at `/hubs/realtime`, and Project Media through `mebabl_storage`
2.0.2. The API authenticates the current Application session, then resolves the
canonical Project `Account` from that session. Application identity establishes
the client connection; it does not partition conversations, membership,
privacy, blocking, messages, reads, reactions, pins, or retention settings.

## Identity contract

- Use `accountId` for conversation participants, participant management,
  read receipts, reactions, presence events, and block operations.
- Use `senderAccountId` and `forwardedFromAccountId` for message author fields.
- Use `pinnedByAccountId` for pinned message records.
- Create conversations with `participantAccountIds`.
- Never pass `ApplicationUser.Id` as a Chat participant identity.
- Project-scoped conversations are shared by the Project's client applications.

## Media contract

- Upload originals through `mebabl_storage`; the backend resolves the Project
  bucket and owns physical storage keys.
- Wait for `MediaAsset` readiness before creating an attachment.
- `mediaAssetId` is required for every attachment. Chat does not accept device
  paths, bucket identifiers, provider names, object keys, or legacy stored-file
  identifiers.
- Read private attachment bytes only through
  `GET /api/sdk/chat/attachments/{attachmentId}/content`. Authorization is
  derived from the parent message and current active Project conversation
  membership; optional byte ranges are forwarded.
- `DELETE /api/sdk/chat/attachments/{attachmentId}` removes the Chat reference
  only. It never deletes a shared MediaAsset.
- Unreferenced assets are deleted separately through `mebabl_storage`; backend
  media-reference checks remain authoritative.
- The SDK does not expose media delivery URLs for private Chat attachments.

## REST routes

All routes below are relative to `/api/sdk/chat` and require an authenticated
Application session whose Account is active in the same Project.

| Capability | HTTP contract |
|---|---|
| Create/list conversations | `POST/GET /conversations`; inbox uses `cursor`, `limit`, `includeArchived` and returns `{ items, hasMore, nextCursor }` |
| Conversation details | `GET/PATCH /conversations/{conversationId}` |
| Participants and presence | `GET /conversations/{id}/participants` and `/presence` |
| Add/remove/leave participant | `POST /conversations/{id}/participants`, `DELETE /conversations/{id}/participants/{accountId}`, `POST /conversations/{id}/leave` |
| Participant role | `PUT /conversations/{id}/participants/{accountId}/admin` |
| Inbox preferences | `PUT /conversations/{id}/preferences` |
| Message history pages | `GET /conversations/{id}/messages/page` (exclusive `beforeSequence` cursor) |
| Message synchronization | `GET /conversations/{id}/messages/sync` (`afterEventSequence` cursor) |
| Search and threads | `GET /conversations/{id}/messages/search`, `GET /messages/{messageId}/thread` |
| Send voice or text | `POST /conversations/{id}/voice-messages`, `POST /conversations/{id}/messages` |
| Edit/delete/forward | `PATCH /messages/{messageId}`, `DELETE /messages/{messageId}`, `POST /messages/{messageId}/forward` |
| Delivery/read cursors | `PUT /conversations/{id}/delivered`, `PUT /conversations/{id}/read`, `PUT /messages/{messageId}/read` |
| Readers and reactions | `GET /messages/{messageId}/reads`, `GET/POST /messages/{id}/reactions`, `DELETE /messages/{id}/reactions?reaction=...` |
| Pins | `GET /conversations/{id}/pinned-messages`, `POST/DELETE /conversations/{id}/messages/{messageId}/pin` |
| Attachments | `POST/GET /messages/{messageId}/attachments`, `GET /attachments/{attachmentId}/content`, `DELETE /attachments/{attachmentId}` |
| Privacy and blocks | `GET/PUT /privacy`, `POST/DELETE /accounts/{accountId}/block`, `GET /blocked-users` |

Conversation inbox pagination is cursor-based. The cursor is opaque, bound to
Project, Account, and `includeArchived`, and must be passed back unchanged.
Message history uses the monotonic conversation sequence as an exclusive cursor
(`beforeSequence`); incremental recovery uses `afterEventSequence`. The legacy
offset-based message route is not part of this contract. The `senderAccountId`
query parameter filters message search by author.

Project retention is managed by the Developer Console at
`/api/projects/{projectId}/chat/settings` (GET/PUT). There is no SDK endpoint for
per-Application Chat retention because the policy belongs to the Project.

## Realtime contract

The SignalR hub path is `/hubs/realtime`. The SDK joins project-owned
conversation groups with `JoinConversation` and `LeaveConversation`, and sends
typing signals with `StartTyping` and `StopTyping`.

Events include `messageReceived`, `messageUpdated`, `messageDeleted`,
`messageRead`, `reactionAdded`, `reactionRemoved`, `conversationDelivered`,
`conversationRead`, `conversationUpdated`, `attachmentAdded`,
`attachmentRemoved`, `participantAdded`, `participantRemoved`,
`participantLeft`, `participantRoleChanged`, `userTyping`, and
`userStoppedTyping`, plus the separate call-signaling events.

Realtime events are best-effort hints. Message event sequence numbers and the
`/messages/sync` endpoint provide durable recovery after reconnect. Chat
conversation groups are Project-scoped; Realtime Channels and call sessions
remain separately scoped resources.


Media kinds use the backend persisted values: Image=1, Video=2, Audio=3, File=4. Voice-message upload requires an Audio MediaAsset and is processed by the Project Media Engine before attachment.
