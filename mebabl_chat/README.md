# mebabl_chat

Flutter SDK for project-scoped conversations and realtime messaging. Chat uses
the authenticated Application User session from the shared `MebablCore` and
stores attachment references to the unified Project Media service.

## Requirements

- Dart `>=3.8.1 <4.0.0`
- Flutter `>=3.32.0`
- `mebabl_core: ^1.4.0`
- `mebabl_storage: ^2.0.1`

## Installation

```yaml
dependencies:
  mebabl_chat: ^2.0.0
  mebabl_storage: ^2.0.1
```

For a local SDK workspace, use path dependencies for `mebabl_core`,
`mebabl_storage`, and `mebabl_chat`.

## Initialize

Create one Storage service and share it with Chat and other SDK modules:

```dart
final media = MebablStorageService(core: core);
final chat = MebablChatService(core: core, mediaService: media);

final realtime = MebablChatRealtimeClient(
  core: core,
  getAccessToken: () => core.tokenStorage.getAccessToken(),
);
```

The application owns the shared `media` service and disposes it when the
application shuts down. If Chat creates its own Storage service, call
`chat.dispose()` to release its delivery client.

## Send messages

```dart
final sent = await chat.sendMessage(
  conversationId: conversationId,
  content: 'Hello',
);

await chat.sendMessage(
  conversationId: conversationId,
  content: 'Reply',
  replyToMessageId: sent.id,
);
```

The SDK creates a `clientMessageId` for idempotent send behavior. Persist and
reuse the same ID when retrying queued messages. The backend derives the thread
root from `replyToMessageId`.

## Attach media

Upload and attach a local file through one operation:

```dart
final attachment = await chat.uploadAndAttachFile(
  messageId: messageId,
  filePath: pickedFile.path,
  kind: 'image',
);
```

For files already uploaded through the shared Storage SDK, attach the returned
MediaAsset ID directly:

```dart
await chat.attachFileToMessage(
  messageId: messageId,
  mediaAssetId: mediaAsset.id,
  kind: 'image',
);
```

The helper waits for server-side processing before attaching. To display an
attachment, request a short-lived delivery URL:

```dart
final delivery = await chat.createAttachmentDeliveryLink(
  attachment: attachment,
);
final imageUrl = delivery.url;
```

Do not persist or log delivery URLs. Request a fresh link when needed.

Remove an attachment with `deleteMessageAttachment`. This removes the Chat
reference only; it does not delete a shared MediaAsset. Delete the MediaAsset
through `mebabl_storage` only after no resource references remain.

## Voice messages

```dart
final voiceMessage = await chat.uploadAndSendVoiceMessage(
  conversationId: conversationId,
  filePath: recordingPath,
  durationMilliseconds: duration.inMilliseconds,
);
```

The backend validates the audio format, duration, ownership, readiness, and
Project scope. It creates the voice message and attachment atomically.

## Share a Content post in Chat

```dart
await chat.sendPostShare(
  conversationId: conversationId,
  postId: postId,
);
```

The recipient loads the post through Content API with their own permissions.

## Realtime

The current backend hub is `/hubs/realtime`. Join conversation groups with
`JoinConversation`, leave with `LeaveConversation`, and send typing indicators
through `StartTyping` and `StopTyping`. Use the REST sync endpoint after
reconnect to recover missed events.

See `BACKEND_COMPATIBILITY.md` for the API contracts.
