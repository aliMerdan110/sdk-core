# mebabl_posts 2.0.1

Project-scoped post SDK for Babilo Platform. This package is retained as the
client module for creating, reading, updating, and deleting posts. Ownership is
represented by `ownerAccountId`; the backend is authoritative for Project
membership, visibility, and permissions.

## Architecture

- Posts belong to a Project Account, not to an application-local user.
- Post images, videos, and audio are Project `MediaAsset` records.
- Upload and media delivery are handled by `mebabl_media`.
- This package does not upload files, own storage buckets, or accept raw
  `StoredFile` IDs as post attachments.
- Authorization is evaluated by the backend. Client-side fields do not grant
  access.

## Dependencies

This release requires Dart 3.9.2 or newer and Flutter 3.35.0 or newer, matching the current SDK dependency baseline.

```yaml
dependencies:
  mebabl_core: ^1.6.1
  mebabl_posts: ^2.0.1
```

The host application initializes `MebablCore` and the project account's SDK
authentication session before creating the service:

```dart
final core = await MebablCore.initialize();
final posts = MebablPostService(core: core);
```

## Create a text post

```dart
final post = await posts.create(text: 'Hello from Babilo');
```

## Create a post with media

Upload media using `mebabl_media`, wait until processing reaches `Ready`, then
attach the returned MediaAsset IDs:

```dart
final media = MebablMediaService(core: core);
final uploaded = await media.uploadFile(filePath: imagePath);

final post = await posts.create(
  text: 'A post with an image',
  mediaAssetIds: [uploaded.id],
);
```

The backend must verify that every MediaAsset belongs to the same Project,
is ready, is not deleted, and is attachable by the authenticated account.
The media URL returned in a post is a route descriptor; Media Rules remain the
source of authorization for content bytes.

## Read and update posts

```dart
final post = await posts.get(postId: postId);
final postsPage = await posts.list(page: 1, pageSize: 20);
final updated = await posts.updateText(
  postId: postId,
  text: 'Updated text',
);
await posts.delete(postId: postId);
```

`list` currently follows the existing backend's `page` / `pageSize` contract
and returns the array currently emitted by that endpoint. The backend source
was not included with this package archive, so this release does not invent a
cursor query contract. A later backend phase should replace page-number
pagination with a stable cursor envelope (`items`, `hasMore`, `nextCursor`).

## Routes currently represented by this client

| Operation | Method | Route |
|---|---|---|
| Create | POST | `/api/sdk/content/posts` |
| Get one | GET | `/api/sdk/content/posts/{postId}` |
| List | GET | `/api/sdk/content/posts?page={page}&pageSize={pageSize}` |
| Update text / visibility | PUT | `/api/sdk/content/posts/{postId}` |
| Delete | DELETE | `/api/sdk/content/posts/{postId}` |

## Backend alignment required

This package's 2.x model expects `ownerAccountId` in post responses and
`mediaAssetId` on every attachment. Before deploying this SDK, the backend
Content API must expose those fields and must no longer require or emit
`ownerId`, `storageFileId`, or application-scoped ownership for posts. That
backend source was not part of the uploaded archive and has not been modified
or runtime-verified in this task.
