# mebabl_stories

Flutter SDK for Project-scoped ephemeral Stories. Stories reference the same
Project MediaAssets used by Content, Commerce, Profiles, and Chat.

## Requirements

- Dart `>=3.8.1 <4.0.0`
- Flutter `>=3.32.0`
- `mebabl_core: ^1.4.0`
- `mebabl_storage: ^2.0.1`

## Initialize shared services

```dart
final media = MebablStorageService(core: core);
final stories = MebablStoriesService(core: core, mediaService: media);
```

Share the same `MebablStorageService` instance with other SDK modules. The
application owns and disposes the shared service.

## Upload and create a story

```dart
final story = await stories.uploadAndCreateStory(
  filePath: pickedFile.path,
  audience: 'Followers',
  caption: 'A moment from today',
);
```

The SDK uploads the media with `Unlisted` visibility, waits for backend
processing, verifies the media kind and story limits, then creates the story
using its `mediaAssetId`. The backend remains authoritative for ownership,
authorization, media integrity, audience visibility, and expiry.

For an asset already uploaded by another module:

```dart
final story = await stories.createStory(
  mediaAssetId: mediaAsset.id,
  caption: 'A moment from today',
);
```

## Display story media

Story DTOs expose `mediaAssetId`, not a permanent media URL. Obtain a
short-lived, server-authorized link when the story is displayed:

```dart
final delivery = await stories.createStoryDeliveryLink(story: story);
final mediaUrl = delivery.url;
```

Use `MebablMediaVariantKind` to request a processed variant. Do not persist or
log delivery URLs; request a fresh link when needed.

## Read the stories feed

```dart
final groups = await stories.getFeed(page: 1, pageSize: 20);

for (final group in groups) {
  for (final story in group.stories) {
    print('${story.username}: ${story.expiresAtUtc}');
  }
}
```

Retrieve one user's stories with `getUserStories(userId)`. Expired stories are
filtered from parsed groups.

## Views and reactions

```dart
await stories.markViewed(story.id);
await stories.react(story.id, type: 'Love');
await stories.removeReaction(story.id);
```

Supported reactions: `Like`, `Love`, `Laugh`, `Wow`, `Sad`, and `Angry`.

## Viewers and deletion

```dart
final viewers = await stories.getViewers(story.id, page: 1, pageSize: 30);
await stories.deleteStory(story.id);
```

Deleting a story removes its resource reference. It does not delete the shared
MediaAsset. Delete media separately through `mebabl_storage` only after all
resource references have been removed.

## API

Base path: `/api/sdk/stories`. Operations use the authenticated Application
User session.

| Method | Route |
|---|---|
| `getFeed` | `GET /feed` |
| `getUserStories` | `GET /users/{userId}` |
| `createStory` | `POST /` |
| `markViewed` | `POST /{storyId}/views` |
| `react` | `POST /{storyId}/reactions` |
| `removeReaction` | `DELETE /{storyId}/reactions` |
| `getViewers` | `GET /{storyId}/viewers` |
| `deleteStory` | `DELETE /{storyId}` |

The backend assigns the 24-hour expiry and enforces authorization and Project
policies. The SDK checks GUIDs, page sizes, audience values, caption length,
media readiness, and local story media constraints before sending requests.
