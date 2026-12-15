# mebabl_stories

Flutter SDK for Project-scoped ephemeral Stories. Stories, views, and reactions
belong to a Project and canonical Account, while media is stored as a shared
Project MediaAsset used by Content, Commerce, Profiles, Chat, and other modules.

## Requirements

- Dart `>=3.9.2 <4.0.0`
- Flutter `>=3.35.0`
- `mebabl_core: ^1.6.1`
- `mebabl_storage: ^2.3.0`

## Initialize shared services

```dart
final media = MebablStorageService(core: core);
final stories = MebablStoriesService(core: core, mediaService: media);
```

Share one `MebablStorageService` instance with the other SDK modules. The
application owns and disposes the shared service.

## Upload and create a story

```dart
final story = await stories.uploadAndCreateStory(
  filePath: pickedFile.path,
  audience: 'Followers',
  caption: 'A moment from today',
);
```

The SDK uploads media as `Unlisted`, waits for backend processing, validates
its kind/size/duration, and creates the story using its `mediaAssetId`. The
backend assigns Project ownership and the 24-hour expiry from the authenticated
Account context and server clock.

For an asset already uploaded by another module:

```dart
final story = await stories.createStory(
  mediaAssetId: mediaAsset.id,
  caption: 'A moment from today',
);
```

## Display story media

Story DTOs expose `mediaAssetId`, not a permanent media URL. Obtain a short-lived
server-authorized delivery link when the story is displayed:

```dart
final delivery = await stories.createStoryDeliveryLink(story: story);
final mediaUrl = delivery.url;
```

The backend checks the viewer's Project Story access before issuing the ticket.
Do not persist or log delivery URLs; request a fresh link when needed.

## Read the Project story feed

```dart
var page = await stories.getFeed(limit: 20);
for (final group in page.items) {
  for (final story in group.stories) {
    print('${group.accountId}: ${story.expiresAtUtc}');
  }
}

if (page.hasMore && page.nextCursor != null) {
  page = await stories.getFeed(cursor: page.nextCursor, limit: 20);
}
```

Retrieve one Account's stories with `getAccountStories(accountId)`. Expired
stories are filtered from parsed groups.

## Views and reactions

```dart
await stories.markViewed(story.id);
await stories.react(story.id, type: 'Love');
await stories.removeReaction(story.id);
```

Supported reactions: `Like`, `Love`, `Laugh`, `Wow`, `Sad`, and `Angry`.

## Viewers and deletion

```dart
var viewers = await stories.getViewers(story.id, limit: 30);
if (viewers.hasMore && viewers.nextCursor != null) {
  viewers = await stories.getViewers(
    story.id,
    cursor: viewers.nextCursor,
    limit: 30,
  );
}
await stories.deleteStory(story.id);
```

Only the owner Account can inspect the viewer list. Deleting a story soft-deletes
the story, views, and reactions. The shared MediaAsset is not deleted
implicitly; Storage rejects deletion while any active resource still references
it.

## API

Base path: `/api/sdk/stories`. Requests use the authenticated Account session.
All ownership, audience visibility, moderation, media processing, expiry,
quotas, and authorization checks remain server-side. Feed and viewer endpoints
use opaque Project/Account-bound cursors instead of page offsets.


## Resource ownership and validation

The service owns a Storage service only when one is not supplied to its
constructor. If the application supplies a shared `MebablStorageService`,
the application remains responsible for disposing it. Upload helpers validate
caption, audience, file arguments, byte size, and processing timeouts before
starting an upload. A failed story creation attempts to delete the uploaded
asset; the backend's active-reference guard remains authoritative.

Story feed/group parsers reject malformed collection entries instead of
silently omitting them. Expired stories are filtered from groups using UTC
expiry timestamps.


## License

The source archive did not contain a valid license text. Add the license
selected by the package owner before publishing this release.
