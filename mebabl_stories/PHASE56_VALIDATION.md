# Phase 56 — Stories Project/Account Validation

## Static review completed

- [x] Story entities store `ProjectId` and canonical `AccountId` ownership only.
- [x] Story, view, and reaction foreign keys enforce same-Project Account/resource relationships.
- [x] SDK DTOs and models use `ownerAccountId` / `accountId`.
- [x] Legacy `/users/{userId}` endpoint and SDK methods are removed.
- [x] Feed and viewers use opaque cursor page contracts; no `offset/page/pageSize` API remains.
- [x] Media uses the shared Project Media service and Unlisted MediaAssets.
- [x] Story playback uses short-lived delivery links, not permanent media URLs.
- [x] Project analytics, usage, operations, and quota queries count Stories at Project scope.
- [x] Model snapshot and Phase56 migration include the new Project/Account relations and indexes.
- [x] Migration preflight rejects unmappable owners/viewers/reactors, cross-Project references, media-owner mismatches, and duplicate active Account-level reactions/views.
- [x] Package configuration files and test sources are retained; build caches were excluded from the release archive.

## Required in the consuming development environment

- [ ] `dotnet build .\src\Mebabl.Platform.API\Mebabl.Platform.API.csproj -c Release`
- [x] Phase 56 migration `20261212130000_Phase56ProjectScopedStoriesIdentity` was applied in the backend workspace.
- [x] Phase 56 migration SQL/preflight was reviewed and the migration was applied.
- [ ] `flutter pub get` for the Stories package.
- [ ] `flutter analyze`
- [ ] `flutter test`
- [ ] Integration-test Story creation, feed pagination, privacy/follow/block rules, mark-viewed idempotency, reactions, viewer pagination, expiry, and media delivery tickets.

Native .NET, Dart, and Flutter commands were not available in the artifact environment; no build or runtime test success is claimed. Later Phase 57 Social Privacy / Social Graph changes and the pending Phase 57.8 ownership migration must be verified against the active backend before release.
