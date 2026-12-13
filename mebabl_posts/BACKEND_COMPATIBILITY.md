# Backend alignment — mebabl_posts 2.0.1

## Required identity contract

- Post response owner field: `ownerAccountId`.
- Ownership scope: `ProjectId + OwnerAccountId`.
- No application-local `ownerId` / `OwnerUserId` ownership semantics.
- The authenticated SDK session must resolve to an Account in the active Project.

## Required media contract

- Create request accepts `mediaAssetIds`.
- Post attachment response includes a non-null `mediaAssetId` for each
  attachment.
- No `storageFileIds` request field and no `storageFileId` attachment field.
- Every referenced asset must belong to the same Project and satisfy the
  backend's media authorization and processing rules.

## Existing routes carried forward

The archive documents these existing routes:

- `POST /api/sdk/content/posts`
- `GET /api/sdk/content/posts/{postId}`
- `GET /api/sdk/content/posts?page={page}&pageSize={pageSize}`
- `PUT /api/sdk/content/posts/{postId}`
- `DELETE /api/sdk/content/posts/{postId}`

The backend source was not included in the package archive. Route existence, DTO serialization, authorization policy, and EF ownership constraints must be verified against the current backend source before runtime integration. The Project Account ownership migration must be applied before deploying this strict ownerAccountId contract.

## Pagination follow-up

The current list contract is page-number based. The recommended next contract
is cursor pagination with a stable ordering and project/account-bound cursor.
Do not change the client URL to a cursor route until the backend endpoint is
implemented and tested.
