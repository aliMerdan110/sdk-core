## 2.1.1

- Align the shared Project Media dependency with `mebabl_storage ^2.3.0` (Audio/File enum and media upload contract).

## 2.1.0

- Align `mebabl_core` and `mebabl_storage` dependencies with the current SDK releases.
- Raise the minimum Dart/Flutter versions to match the current dependency baseline.
- Validate story upload inputs before transferring media.
- Reject malformed feed, story-group, and viewer collection entries rather than silently dropping them.
- Normalize and validate viewer Account identity fields.
- Remove generated build, IDE, and local package-resolution artifacts from the source archive.

## 2.0.0

- Move Story ownership, views, reactions, and returned identities to Project/Account.
- Replace the user story route with `/accounts/{accountId}`.
- Replace offset/page pagination with Project/Account-bound opaque cursors.
- Keep uploads and playback on the shared Project Media service.
- Remove permanent media-content URL dependency from Story DTOs.

## 1.3.0

- Integrate Story media with the shared Project Media service.
- Upload story media as Unlisted and wait for processing before creating Stories.
- Use short-lived media delivery links for playback.
