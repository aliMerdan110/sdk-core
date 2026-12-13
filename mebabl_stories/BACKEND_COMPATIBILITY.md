# Backend Compatibility — Phases 56–57

Package: `mebabl_stories` 2.1.0  
Required dependencies: `mebabl_core ^1.6.1`, `mebabl_storage ^2.2.0`

## Project/Account Story contract

Stories, views, and reactions are owned by `ProjectId` and canonical `AccountId`.
`ApplicationId` and `ApplicationUserId` are not part of Story ownership or the
Story SDK DTO contract. Authenticated user tokens are still used to establish
the caller's Account session and to evaluate Project IAM permissions.

| SDK operation | HTTP route |
|---|---|
| `getFeed` | `GET /api/sdk/stories/feed?cursor=...&limit=...` |
| `getAccountStories` | `GET /api/sdk/stories/accounts/{accountId}` |
| `createStory` | `POST /api/sdk/stories` |
| `markViewed` | `POST /api/sdk/stories/{storyId}/views` |
| `react` | `POST /api/sdk/stories/{storyId}/reactions` |
| `removeReaction` | `DELETE /api/sdk/stories/{storyId}/reactions` |
| `getViewers` | `GET /api/sdk/stories/{storyId}/viewers?cursor=...&limit=...` |
| `deleteStory` | `DELETE /api/sdk/stories/{storyId}` |

Feed and viewer collections return `{ items, hasMore, nextCursor }` pages.
Cursors are opaque and scoped to the authenticated Project and Account.

## Project Media integration

- Uploads use the shared `MebablStorageService` from `mebabl_storage ^2.2.0`.
- Story uploads explicitly request `Unlisted` visibility.
- Only ready image/video MediaAssets are accepted; the maximum is 100 MiB and
  videos are limited to 60 seconds.
- Story playback requests a short-lived delivery ticket through the Storage SDK.
  The media authorization engine now treats a readable active Project Story as
  a valid parent-resource grant and checks the same audience/follow/mute/block
  policy before issuing the ticket.
- The SDK does not consume or persist a permanent `MediaContentUrl`.
- Deleting or expiring a Story does not delete the shared MediaAsset.

## Relationship and privacy source

Story ownership, views, and reactions use canonical Project Accounts. Story
audience checks, follow relationships, mute state, and Account blocks are
evaluated by the backend authorization path against the Project-scoped Social
Graph and Account privacy rules introduced in Phase 57. The SDK does not
reconstruct these relationships locally and does not treat legacy
ApplicationUser identifiers as authorization identities.

The target database must have the Phase 57 migrations applied:
`20261212180000_Phase57AccountScopedSocialPrivacy` and
`20261212190000_Phase57ProjectScopedSocialGraph`. The later
`20261212200000_Phase578ProjectAccountSocialContentOwnership` migration was
reported Pending in the latest development state; confirm its final scope and
application before declaring full platform integration complete.

## Validation boundary

The source and contracts were aligned against the Phase 56 backend contract and
its existing Project Media delivery path. Native `dotnet build`, EF migration
scaffolding/application, `flutter analyze`, and `flutter test` must still be run
in the development environment because those toolchains are unavailable in the
artifact environment.


## SDK-side request validation

- Captions are trimmed and limited to 300 characters.
- Audience is restricted to `Followers` or `Public`.
- In-memory uploads must contain 1 byte through 100 MiB and have a non-empty file name.
- Processing timeout and polling interval must be positive.
- Malformed story/group/viewer entries fail parsing with `FormatException`; they are not silently discarded.
