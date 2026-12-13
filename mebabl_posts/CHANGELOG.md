# Changelog

## 2.0.1

- Align the core dependency with `mebabl_core ^1.6.1`.
- Raise the minimum Dart and Flutter SDK constraints to the current dependency baseline.
- Validate post visibility in the public create-request model, not only in the service.
- Refresh package and backend compatibility documentation.


## 2.0.0

- Move post model ownership from `ownerId` to `ownerAccountId`.
- Require Project Media `mediaAssetId` for every post attachment.
- Remove StoredFile attachment compatibility from request and response models.
- Remove raw storage-file IDs from the post creation API.
- Align documentation with Project / Account ownership.

## 1.2.0

- Added post visibility values: `Public`, `Followers`, and `Private`.
- Added visibility to post creation and optional visibility updates.
