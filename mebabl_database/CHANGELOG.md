## 1.9.3

- Import and expose the offline persistence model types consistently from the public service and document APIs.
- Align the SignalR callback signatures and argument nullability with `signalr_hub 2.3.0`.
- Correct the reconnect delay list type for the pinned SignalR client.
- Remove invalid constant initialization from `DocumentSnapshot` while preserving cache metadata defaults.
- Declare Flutter as a direct SDK dependency because the package directly uses Flutter lifecycle and platform APIs.

# 1.9.2

- Raise the minimum Dart SDK to 3.9.2 and Flutter SDK to 3.35.0 to match the resolved `signalr_hub` / `sse_channel` dependency requirements.

## 1.9.1

- Align the package dependency with `mebabl_core ^1.6.1`.
- Correct the installation instructions and query capability documentation for the Phase 53.8 operators and their 10-operand / 30-disjunction limits.
- Correct transaction and realtime documentation to reflect the already implemented interactive read-set transactions and optional offline persistence.
- Remove generated Flutter/IDE/build artifacts from the published package archive.

## 1.9.0 - Phase 53.8

- Added `ArrayContains`, `ArrayContainsAny`, `In`, and `NotIn` query operators with backend-aligned operand and disjunction limits.
- Added local partial-cache evaluation for the new collection operators, nested JSON paths, sorting, offset/limit, and document-key search.
- Added strict parsing for cached query-page metadata flags.
- Kept authorization denials out of offline fallback; only network/timeout failures can use local cache.
- Backend requires the Phase 53.8 JSONB GIN index migration for array containment query acceleration.

## 1.8.0

- Added interactive optimistic transactions through `transactions.runTransaction()`: transaction-scoped document reads, read-your-read caching, read-before-write enforcement, read-set version validation, and bounded automatic retry on HTTP 409 conflicts.
- Added read-only transaction commits and support for reading a missing document as a transaction dependency; collection-wide `get` authorization is required when ownership cannot be established for a missing document.
- Added optional persistent offline storage using Sembast (native local database and Web IndexedDB), partitioned by the composite Project + Account scope even when a custom database filename is supplied.
- Added network-first document/query reads with cache fallback only for transport failures, and cached snapshots expose `isFromCache` and `hasPendingWrites`.
- Added a durable ordered offline write journal for create, replace, partial update, transforms, and delete; local writes are optimistic and are synchronized sequentially after connectivity returns.
- Added pending-write inspection, blocked-write retry, explicit conflict resolution (`acceptServer` or `keepLocal`), and an explicit local-data clear API for sign-out/account lifecycle handling.
- Preserved pending optimistic changes when remote reads refresh the local cache; successful server commits are acknowledged atomically with subsequent queued-write version rebasing so cache-refresh failures cannot replay already committed operations.
- Kept transaction callbacks online-only and documented that callbacks can be invoked more than once; callbacks must not perform external side effects. Offline transactions and local query re-evaluation are not simulated.
- Added retrying SignalR subscription startup when the app opens offline, while keeping snapshots and document data subject to authoritative HTTP reads and Security Rules.
- Requires `connectivity_plus 6.1.5`, `sembast 3.8.5+1`, `sembast_web 2.4.2`, `path_provider 2.1.5`, and `path 1.9.1`.

## 1.7.0

- Added server-evaluated `increment`, `arrayUnion`, and `serverTimestamp` field transforms for both create and update writes.
- Added partial nested-field writes through `documents.updateFields()` without replacing the full document.
- Added `database.transactions.commit()` for atomic create/update/delete operations across multiple Project collections.
- Added expected-version preconditions to every transaction update/delete; stale writes are rejected with HTTP 409 and never partially committed. Security Rule denials keep the existing authorization response instead of being mislabeled as transaction conflicts.
- Kept document writes and Database change Outbox events inside the same PostgreSQL transaction.
- Bulk-loaded published Security Rules once per write set and evaluated every document mutation against its own collection rule, avoiding per-operation identity and policy lookups.
- Bulk-loaded collection rules and composite-index metadata for multi-collection commits to avoid N+1 collection-resolution queries.
- Unified the 500-operation and 1 MiB aggregate request limits and tightened response validation for create/update/delete results.
- Retained the legacy same-collection `batchWrite()` contract for compatibility and deprecated it in favor of `database.transactions.commit()` for new multi-collection and transform-aware writes.
- Requires `mebabl_core ^1.6.0`.

## 1.6.0

- Added Firestore-style document and query snapshot streams over a Project-scoped SignalR hub.
- Added reconnect-safe subscription restoration and periodic session/Security Rule revalidation.
- Snapshot events carry metadata only; each change re-fetches via the Database HTTP API so Security Rules and query semantics remain server-authoritative.
- Added listener lifecycle disposal and snapshot/event contract tests.
- Collection listeners receive invalidation-only metadata; document identifiers and versions are sent only to authorized direct-document groups.
- Added mobile reconnect handling guidance, Web CORS requirements, Worker/Redis backplane requirements, and an exact SignalR client dependency pin.
- Requires `mebabl_core ^1.6.0` and pins `signalr_hub 2.3.0` pending the platform integration test matrix.

## 1.5.0

- Align nested JSON field-path validation across SDK, Application validation, and the registered PostgreSQL query provider.
- Support nested query filters such as `shipping.address.city` using the existing backend JSONB path evaluator.
- Expose the backend-supported `version` sort field consistently in the API contract and Flutter SDK.
- Add `updateAndGetVersion()` to return and validate the next document version from the response ETag while preserving the original `update()` return type for source compatibility.
- Remove the unused duplicate Application-layer query builder so the registered PostgreSQL provider is the single query implementation.
- Expose document `ETag` headers through the SDK and Console CORS policies so Flutter Web can read the next version after an update.
- Match SDK cursor-token validation to the backend's unpadded URL-safe Base64 format.
- Deprecate the unbounded document-list SDK method in favor of Query Engine pagination.
- Document the current Firebase-like capability boundaries instead of implying unsupported Firestore features.

## 1.4.0

- Updated the `mebabl_core` dependency to `^1.5.1` for unified request IDs and API error handling.
- Aligned query sort validation with the backend; only `createdAt`, `updatedAt`, and `key` are supported.
- Require canonical GUID document IDs before issuing API requests and when parsing document/query/batch responses.
- Enforce the query pagination response invariant: exactly one continuation value on non-terminal pages and none on terminal pages.
- Validate batch response collection, result count, ordering, and operation types against the submitted batch.
- Reject invalid control characters consistently with backend validation.

## 1.3.0

- Added read-only Database access using the limited Public Application JWT.
- Added `publicApplication` to collection discovery, document get/list, and Query Engine pagination.
- Kept create, update, delete, and batch writes restricted to the authenticated Account session.
- Raised the minimum `mebabl_core` dependency to 1.4.0.
