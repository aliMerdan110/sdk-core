# Phase 55 — Calls Project/Account Migration and SDK Contract Validation

## SDK package

- [x] Package version is `2.1.0`.
- [x] The only Calls realtime dependency is the shared `mebabl_chat: ^4.1.1` connection.
- [x] The client accepts `currentAccountId`.
- [x] Group-call inputs use `participantAccountIds`.
- [x] Session models require `initiatorAccountId`.
- [x] Participant models require `accountId`.
- [x] WebRTC signaling uses `fromAccountId` and `toAccountId`.
- [x] History uses `items`, `hasMore`, and opaque `nextCursor`; offset paging is removed.
- [x] Legacy wire fields are rejected by the session model test.
- [x] Duplicate model tests and generated lock/cache artifacts are excluded from the release archive.

## Backend ownership

- [x] `CallSession` uses `ProjectId` and `InitiatorAccountId`.
- [x] `CallParticipant` uses `ProjectId` and `AccountId`.
- [x] `CallQualitySample` uses `ProjectId`.
- [x] REST history and detail query by Project and Account membership.
- [x] Project management sessions and quality history use cursor paging.
- [x] Project quotas and usage/operations telemetry aggregate calls by `ProjectId`.
- [x] Signaling throttles are keyed by Project and Account.
- [x] Call lifecycle and SignalR groups are Project-scoped.
- [x] Live routing resolves all active app-level presence leases to canonical Project Accounts.
- [x] Device/application IDs remain only in authenticated session/presence and notification transport.
- [x] Expiration event name is the singular `callInvitationExpired` and matches the SDK.
- [x] Calls automatically joins the Project conversation group after `incomingCall`, so an invitee receives expiry/lifecycle events before accepting.

## Database migration

Migration: `20261212100000_Phase55ProjectScopedCallsIdentity`

The migration backfills call initiators and participants through the exact legacy
`ApplicationUsers` projection (ProjectId + ApplicationId + ApplicationUserId).
It aborts before data mutation if identity mappings, Project boundaries, initiator
rows, participant uniqueness, quality-sample ownership, or project-wide active-call
uniqueness are invalid. It does not merge or discard ambiguous call records.

The migration removes legacy application/user columns, creates Project/Account
indexes, and intentionally has no normal `Down()` implementation because the
original projection identity is not reconstructible after those columns are removed.

## Validation limitation

This package and backend were statically inspected in the artifact environment.
`dotnet`, `flutter`, and `dart` executables are unavailable there, so no native
build, analyzer, test runner, PostgreSQL execution, or runtime SignalR/WebRTC test
is claimed. Run the build and package checks in the development environment
before applying the new migration.
