# mebabl_chat 4.1.1

Flutter SDK for Project-scoped conversations, messaging, reactions, privacy,
read state, realtime synchronization, and call signaling. Chat identity is the
canonical `Account` in the Project; `ApplicationUser` is only the authenticated
client projection used to establish the current session.

## Requirements

- Dart `>=3.9.2 <4.0.0`
- Flutter `>=3.35.0`
- `mebabl_core: ^1.6.1`
- `mebabl_storage: ^2.3.0`

## Installation

```yaml
dependencies:
  mebabl_chat: ^4.1.1
  mebabl_storage: ^2.3.0
```

Use the same initialized `MebablCore` instance for all Babilo SDK modules.
Chat reuses the shared Project Media service:

```dart
final media = MebablStorageService(core: core);
final chat = MebablChatService(core: core, mediaService: media);

final realtime = MebablChatRealtimeClient(
  core: core,
  getAccessToken: () => core.tokenStorage.getAccessToken(),
);
```

The application owns the shared `media` service and disposes it when shutting
down. Call `chat.dispose()` only when Chat created and owns its own media service.

## Project identity and conversations

All participant arguments and responses use `accountId` values. The same Account
can participate in conversations from any client application registered in its
Project. Do not send an ApplicationUser ID as a Chat participant ID.

```dart
final conversation = await chat.createConversation(
  type: 'direct',
  participantAccountIds: [otherAccountId],
);

final sent = await chat.sendMessage(
  conversationId: conversation.id,
  content: 'Hello',
);

await chat.sendMessage(
  conversationId: conversation.id,
  content: 'Reply',
  replyToMessageId: sent.id,
);
```

The SDK creates a `clientMessageId` for idempotent send behavior. Persist and
reuse the same ID when retrying queued messages. The backend derives the thread
root from the reply relationship.

## Attachments and Project Media

Upload originals through `mebabl_storage`, wait until the resulting `MediaAsset`
is ready, then attach its ID:

```dart
final attachment = await chat.uploadAndAttachFile(
  messageId: messageId,
  filePath: pickedFile.path,
  kind: 'image',
);

await chat.attachFileToMessage(
  messageId: messageId,
  mediaAssetId: uploadedAsset.id,
  kind: 'image',
);
```

Every Chat attachment requires a valid Project `MediaAsset` ID. Device paths,
bucket IDs, provider names, storage keys, and legacy stored-file IDs are not
Chat API inputs. To display or play a private attachment, use only the Chat
content endpoint:

```dart
final content = await chat.openAttachmentContent(
  attachmentId: attachment.id,
);
// Feed content.stream into the image/audio/file pipeline.
```

The endpoint checks active conversation membership and supports byte ranges
when the backing stream supports seeking. Deleting an attachment removes only
the Chat reference; it does not delete the shared MediaAsset. Delete a media
asset through `mebabl_storage` only after backend reference checks allow it.

Voice messages are created through the backend voice-message operation, which
validates the media asset and creates the message and attachment atomically.

## Realtime and recovery

Connect to `/hubs/realtime`. Join and leave conversation groups with
`JoinConversation` and `LeaveConversation`; use `StartTyping` and `StopTyping`
for typing state. Realtime event payloads identify people with `accountId` and
message authors with `senderAccountId`.

Realtime events are synchronization hints, not a durable queue. After reconnect,
call the message sync API using `afterEventSequence` to recover changes and
deleted-message tombstones. See `BACKEND_COMPATIBILITY.md` for the full contract.
