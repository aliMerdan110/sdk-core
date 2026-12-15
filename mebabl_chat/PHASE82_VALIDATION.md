# Phase 8.2 — Chat SDK integration validation

Target package: `mebabl_chat 4.0.0`

## Reviewed contracts

- All 39 SDK REST route/verb templates, including the Dio streaming content
  request, were matched one-to-one with the 39 routes exposed by
  `SdkChatController` and `SdkChatPrivacyController`. Project retention is a
  separate Developer Console contract in `ProjectChatManagementController`.
- The client uses the Project-owned Chat surface at `/api/sdk/chat`; user
  identity is `AccountId`, resolved from the authenticated Application session
  and scoped to the owning Project.
- The backend owns conversation membership, message sequence allocation,
  read/delivery cursors, privacy, blocking, retention, and attachment access.
- Message history uses sequence cursors (`beforeSequence`) and durable event
  recovery uses `afterEventSequence`; offset pagination is not part of the
  contract.
- SignalR conversation groups are Project-scoped. Device presence leases
  remain application-session scoped, while Call sessions and Realtime Channels
  retain their distinct ownership boundaries.
- Chat media is shared Project Media. Uploads use `mebabl_storage 2.3.0`,
  attachments require a ready `MediaAsset` ID, and private content is accessed
  through the membership-authorized Chat content route.
- Social post sharing and per-Application retention settings are not Chat SDK
  features. Retention is managed as a Project setting by the Developer Console.

## Attachment lifecycle

1. Upload a file through `mebabl_storage`.
2. Wait until the MediaAsset reaches the ready state.
3. Attach the MediaAsset ID to a persisted Chat message.
4. Stream private content through the Chat attachment content endpoint.
5. Detach the Chat reference independently from deleting the shared MediaAsset.

Legacy StoredFile-only attachment rows are removed by the earlier Project Media
cleanup migration. This contract does not retain an alternate legacy-storage
read path.

## Verification status

Static source inspection, REST route/verb comparison, identity-field comparison,
legacy-path checks, and package contract test review were completed. Runtime
builds and tests were not run in this environment because `dotnet`, `flutter`,
and `dart` executables are unavailable. Run `dotnet build` and the package's
`flutter analyze` / `flutter test` in the development workspace before
publishing the migration or package.

## Final alignment pass

- Phase 54 (`20261210150000_Phase54ProjectScopedChatIdentity`) migrates
  conversation, participant, message, read, reaction, pin, attachment, privacy,
  block, and retention ownership from ApplicationUser/Application keys to
  Project/Account keys. It validates identity mapping, duplicate collapse,
  cross-Project references, and MediaAsset ownership before applying the
  conversion.
- Social visibility checks read a database projection of the canonical
  Project-level Chat block source of truth; Social no longer owns a duplicate
  block state.
- SignalR conversation groups and Chat privacy events resolve across all
  ApplicationUser projections of the same Project Account. Presence leases
  remain per Application connection, with ProjectId recorded and verified.
- Removed the obsolete `markRead(lastReadSequence)` SDK wrapper and removed the
  redundant caller-supplied `threadRootMessageId` argument. The backend derives
  thread roots from the reply relationship.
- Inbox pagination uses the opaque Project/Account/query-bound cursor in both
  SDK and API. No old offset/page/pageSize inbox contract remains.
- Project retention is owned by the Project management endpoint. The worker
  no longer requires an active client Application to redact expired
  Project-owned message data.

## Release and migration constraints

Phase 54 is an identity conversion, not a reversible schema-only migration.
Its `Down` operation intentionally refuses to run. Take a verified PostgreSQL
backup before applying it. Stop old API instances before the migration, apply
the migration, deploy the matching API, and then release the SDK/Console
contracts together. Rollback requires restoring the pre-Phase-54 backup.

Runtime compilation and tests remain unverified here: `dotnet`, `flutter`, and
`dart` are not installed in the execution environment. The results above are
static-source and contract checks, not a claim that runtime tests passed.
