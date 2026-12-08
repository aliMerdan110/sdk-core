# Backend compatibility — mebabl_chat 2.0.0

This release targets the Chat API and unified Project Media service in backend
phases 43–47. All Chat REST and realtime operations use the shared
`MebablCore` instance and the authenticated Application User JWT.

## Media contract

- Upload originals with `mebabl_storage` through `POST /api/sdk/media/upload`.
- Wait until the returned `MediaAsset` reaches `Ready`.
- Attach the asset by `mediaAssetId`; Chat never accepts a device path, bucket,
  provider key, storage key, or legacy `storedFileId`.
- Read attachment bytes through `MebablStorageService.createDeliveryLink`.
  The server authorizes the media against the current Project and readable
  parent resource before issuing the short-lived ticket.
- `DELETE /api/sdk/chat/attachments/{attachmentId}` detaches the attachment
  from its message. It does not delete the shared MediaAsset.
- Delete an unreferenced MediaAsset separately through `mebabl_storage`.
  The backend rejects deletion while any protected resource still references it.

## Verified routes

| Capability | HTTP contract |
|---|---|
| Create/list conversations | `POST/GET /api/sdk/chat/conversations` |
| Conversation details | `GET /conversations/{conversationId}` |
| Rename conversation | `PATCH /conversations/{conversationId}` |
| Participant list and presence | `GET /conversations/{id}/participants` and `/presence` |
| Add/remove/leave participant | `POST /conversations/{id}/participants`, `DELETE /conversations/{id}/participants/{userId}`, `POST /conversations/{id}/leave` |
| Promote/demote participant | `PUT /conversations/{id}/participants/{userId}/admin` |
| Inbox preferences | `PUT /conversations/{id}/preferences` |
| Messages, pages and sync | `GET /conversations/{id}/messages`, `/messages/page`, `/messages/sync` |
| Send/edit/delete | `POST /conversations/{id}/messages`, `PUT` or `PATCH /messages/{messageId}`, `DELETE /messages/{messageId}` |
| Delivery/read cursor | `PUT /conversations/{id}/delivered` and `PUT /conversations/{id}/read` |
| Per-message readers | `GET /messages/{messageId}/reads` |
| Reactions | `GET/POST /messages/{id}/reactions`, `DELETE /messages/{id}/reactions?reaction=...` |
| Threads/search | `GET /messages/{id}/thread`, `GET /conversations/{id}/messages/search` |
| Voice and attachments | `POST /conversations/{id}/voice-messages`, `POST/GET /messages/{id}/attachments` |
| Pins and forward | `GET /conversations/{id}/pinned-messages`, `POST/DELETE /conversations/{id}/messages/{messageId}/pin`, `POST /messages/{messageId}/forward` |
| Privacy and blocks | `GET/PUT /privacy`, `POST/DELETE /users/{userId}/block`, `GET /blocked-users` |
| Detach message attachment | `DELETE /attachments/{attachmentId}` |
| Chat realtime | `/hubs/realtime` using `JoinConversation`, `LeaveConversation`, `StartTyping`, and `StopTyping` |

## Message and attachment lifecycle

- Chat attachment rows reference `MediaAssetId`.
- Removing an attachment soft-deletes the Chat reference only.
- The shared MediaAsset remains available to other modules that reference it.
- Deleting the MediaAsset is a separate Storage SDK operation and is only
  allowed after protected references have been removed.
- Voice messages are created atomically with their MediaAsset reference.
- The service rolls back an incomplete `sendMessage` operation by deleting the
  newly created message when one of its requested attachments cannot be added.
  It never deletes caller-supplied shared MediaAssets.

## Realtime and recovery

The hub path is `/hubs/realtime`. Join/leave use `JoinConversation` and
`LeaveConversation`; typing uses `StartTyping` and `StopTyping`. Realtime events
are hints, not a durable queue. Use `/messages/sync` to recover missed changes
after reconnect.
