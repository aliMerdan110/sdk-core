# Mebabl Database

`mebabl_database` is the Flutter SDK for the project-scoped, document-oriented database in Mebabl Platform.

Collections are addressed by a stable code such as `user_profiles`. The backend keeps Collection GUIDs internal and materializes a collection automatically as part of the first successful document write. Applications in the same Project share the Project Database, subject to the published Database Security Rules.

## Features

- Project-wide collections addressed by stable collection codes.
- Automatic collection materialization on the first successful write.
- JSON document storage and CRUD operations.
- Optimistic concurrency through document ETags and `If-Match`.
- Query filters over nested JSON fields using dot-separated paths (for example `address.city`).
- Sorting by `createdAt`, `updatedAt`, `key`, or document `version`.
- Search over document keys and cursor pagination for the default stable order.
- Atomic batch writes within one collection through the compatibility `batchWrite()` API.
- Atomic cross-collection write transactions within one Project through `database.transactions.commit()`.
- Interactive read-before-write transactions with a server-validated read set and bounded conflict retries.
- Optional Project + Account-scoped offline persistence, optimistic document writes, and a durable ordered synchronization queue.
- Optimistic conditional writes using each document's expected version.
- Partial nested-field updates, including server-side Increment, ArrayUnion, and ServerTimestamp transforms.
- All network traffic routed through the shared Mebabl Core HTTP client.
- Mebabl Core authentication modes and normalized API errors with request correlation.
- Server-side enforcement of published Database Security Rules.

## Installation

```yaml
dependencies:
  mebabl_database: ^1.4.0
  mebabl_core: ^1.6.1
```

Then run:

```bash
flutter pub get
```

## Requirements

- Flutter 3.35.0 or later.
- Dart 3.9.2 or later.
- `mebabl_core`.
- Flutter SDK (required directly by the realtime lifecycle and offline persistence implementation).
- A configured Mebabl Project and Application.
- A configured Project Application. Authenticated reads and all writes use the Account session; public reads may use the limited Public Application JWT when the published Database Rules grant the `public` principal.

## Initialization

Initialize Mebabl Core before creating the Database service.

```dart
import 'package:flutter/widgets.dart';
import 'package:mebabl_core/mebabl_core.dart';
import 'package:mebabl_database/mebabl_database.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await MebablCore.initialize();

  final database = MebablDatabaseService(
    core: MebablCore.instance,
  );

  runApp(MyApp(database: database));
}
```

## Collections

A collection is identified by its code, not by an internal GUID. Do not create collections manually in the SDK.

```dart
// User-scoped catalog discovery:
final collections = await database.collections.list();

// Public Application reads only. The backend still evaluates published rules:
final publicCollections = await database.collections.list(
  publicApplication: true,
);

for (final collection in collections) {
  print('${collection.code}: ${collection.name}');
}
```

The SDK catalog returns materialized collections discoverable under the caller's published rules. A collection with owner-only access may be addressed by its known code but is not exposed in the global catalog.

A collection can be configured in Developer Console before the first document exists:

1. Define the collection code and its Database Security Rules in the Project Console.
2. Validate and publish the policy.
3. Write the first document from an Application.
4. The backend creates the internal collection record and persists the first document in the same transaction.

A draft policy does not grant SDK access. A missing or unpublished policy fails closed.

## Documents

Documents are JSON objects stored inside a collection. Each document has a backend-generated identifier, a caller-selected key, a version, and timestamps.

### Create

```dart
final document = await database.documents.create(
  collectionCode: 'products',
  key: 'product-001',
  data: {
    'name': 'Product One',
    'price': 100,
    'active': true,
  },
);

print(document.id);
print(document.version);
```

If `products` has a published policy allowing `create`, the backend materializes the collection automatically on this first successful write.

### Get

```dart
final document = await database.documents.get(
  collectionCode: 'products',
  documentId: documentId,
);

// Public Application read; only a matching `public` rule can allow access:
final publicDocument = await database.documents.get(
  collectionCode: 'products',
  documentId: documentId,
  publicApplication: true,
);

print(document.data);
```

### List

```dart
final documents = await database.documents.list(
  collectionCode: 'products',
);

// Public Application list:
final publicDocuments = await database.documents.list(
  collectionCode: 'products',
  publicApplication: true,
);

for (final document in documents) {
  print(document.key);
}
```

Listing requires a published `list` grant. The legacy `documents.list()` endpoint currently loads the entire permitted collection into memory and is deprecated for production-scale reads. Use `database.query.execute()` and `executeNext()` for bounded, paginated reads.

### Update

Updates require the current document version to prevent overwriting a newer version. The SDK reads the new strong ETag returned by the backend and returns the next version, so successive writes do not require an extra read.

```dart
final updatedVersion = await database.documents.updateAndGetVersion(
  collectionCode: 'products',
  documentId: document.id,
  key: document.key,
  data: {
    'name': 'Updated Product',
    'price': 150,
    'active': true,
  },
  expectedVersion: document.version,
);
print(updatedVersion); // The next version, read from the server's ETag.
```

The SDK sends the expected version as a strong ETag in `If-Match`. Both `update()` and `updateAndGetVersion()` use the same response validation; the former keeps the original `Future<void>` signature for compatibility, while the latter returns the new version from the response ETag.

### Delete

```dart
await database.documents.delete(
  collectionCode: 'products',
  documentId: document.id,
  expectedVersion: document.version,
);
```

Document deletion is a soft delete and requires the current version.

### Partial nested-field updates and Field Transforms

Use `updateFields()` when only selected fields should change. The SDK sends field paths and transforms to the backend; the server applies them to the current JSON document and increments its version in one write. The full document is not replaced. The same transforms can be supplied to `DatabaseWriteOperation.create()` so initial server timestamps and counters are assigned before a newly created document is authorized and persisted.

```dart
final nextVersion = await database.documents.updateFields(
  collectionCode: 'inventory',
  documentId: inventory.id,
  expectedVersion: inventory.version,
  setFields: {
    'metadata.lastOrderId': orderId,
  },
  deleteFields: [
    'metadata.legacyLabel',
  ],
  transforms: [
    DocumentFieldTransform.increment('stock.available', -1),
    DocumentFieldTransform.arrayUnion('tags', ['reserved']),
    DocumentFieldTransform.serverTimestamp('updatedAt'),
  ],
);
```

Supported transforms:

- `increment(path, amount)`: adds the numeric operand on the server. A missing or non-numeric field is initialized to the operand. Non-finite results are rejected.
- `arrayUnion(path, values)`: appends only values not already present in the target array. A missing or non-array field is initialized as an array.
- `serverTimestamp(path)`: writes one server-generated UTC timestamp for the commit. Because document payloads are JSON, the stored representation is an ISO-8601 UTC string. The same timestamp instant is used by all ServerTimestamp transforms in a single commit.

A field may be changed only once in one update. Overlapping parent/child paths are rejected. If a nested path crosses an existing non-object parent, the write is rejected rather than replacing that parent and destroying data.

### Atomic transactions across collections

`database.transactions.commit()` atomically applies a bounded set of create/update/delete writes across multiple collections in the same Project. All changes and the corresponding Realtime Outbox events commit together or roll back together.

```dart
final result = await database.transactions.commit([
  DatabaseWriteOperation.create(
    collectionCode: 'orders',
    key: orderId,
    data: {
      'accountId': accountId,
      'status': 'pending',
    },
    transforms: [
      DocumentFieldTransform.serverTimestamp('createdAt'),
    ],
  ),
  DatabaseWriteOperation.update(
    collectionCode: 'inventory',
    documentId: inventory.id,
    expectedVersion: inventory.version,
    transforms: [
      DocumentFieldTransform.increment('stock.available', -1),
      DocumentFieldTransform.serverTimestamp('updatedAt'),
    ],
  ),
]);

for (final operation in result.results) {
  print('${operation.collectionCode}: ${operation.documentId} v${operation.version}');
}
```

Every update and delete must include the version read by the caller. All operations use the authenticated Account session and are checked by the published Project Database Security Rules. A stale expected version, duplicate key, serialization failure, or deadlock returns HTTP 409; Database Security Rules denials use the API's current authorization response (401). Every failure rolls back the entire commit, including its Outbox events.

The `commit()` API is an optimistic atomic **write set**. For read-dependent workflows, use `database.transactions.runTransaction()`: it records document-ID reads and their versions, requires all reads before writes, and asks the backend to validate the complete read set atomically with the write set. It supports read-only commits and bounded retries on version conflicts; transaction-scoped query reads are not supported. A transaction is limited to 500 combined read/write operations and 1 MiB of JSON request data.

## Query Engine

Queries are addressed by collection code. The code is carried in the route; the JSON request contains only query constraints.

```dart
final request = QueryRequest(
  collectionCode: 'products',
  filters: [
    QueryFilter(
      field: 'active',
      operator: QueryOperator.equal,
      value: true,
    ),
    QueryFilter(
      field: 'shipping.address.city',
      operator: QueryOperator.equal,
      value: 'Najaf',
    ),
    QueryFilter(
      field: 'price',
      operator: QueryOperator.greaterThan,
      value: 50,
    ),
  ],
  limit: 25,
);

final page = await database.query.execute(request);

// A public query uses the Public Application JWT. The backend still enforces
// the published `list` rule and filters every document before pagination:
final publicPage = await database.query.execute(
  request,
  publicApplication: true,
);

for (final document in page.items) {
  print(document.data);
}
```

### Supported operators

- `equal`
- `notEqual`
- `greaterThan`
- `greaterThanOrEqual`
- `lessThan`
- `lessThanOrEqual`
- `contains`
- `startsWith`
- `endsWith`
- `arrayContains`
- `arrayContainsAny`
- `inList` (serialized as API operator `In`)
- `notIn`

### Sorting and search

```dart
final request = QueryRequest(
  collectionCode: 'products',
  sorts: [
    QuerySort(
      field: 'createdAt',
      direction: QuerySortDirection.desc,
    ),
  ],
  search: 'product',
  limit: 25,
);
```

Search currently targets document keys. Supported sort fields include `createdAt`, `updatedAt`, `key`, and `version`. Query filtering supports nested JSON object paths up to eight property segments. `arrayContains`, `arrayContainsAny`, `inList` (`In`), and `notIn` are supported. `In` and `ArrayContainsAny` accept 1–10 scalar operands each, and their combined disjunction expansion cannot exceed 30. Arbitrary JSON-field sorting, field projection, and cursor pagination with custom sorts are not currently supported by the backend contract.

## Pagination

The default ordering supports cursor pagination using an opaque page token. Custom sorts use the backend's offset continuation path.

```dart
final request = QueryRequest(
  collectionCode: 'products',
  limit: 25,
);

final firstPage = await database.query.execute(request);

if (firstPage.hasMore) {
  final nextPage = await database.query.executeNext(
    request: request,
    previousPage: firstPage,
  );

  for (final document in nextPage.items) {
    print(document.key);
  }
}
```

`QueryPage` exposes `collectionCode`, `items`, `hasMore`, `nextPageToken`, and `nextOffset`. The maximum page size is 100 documents.

## Batch Writes

The legacy `documents.batchWrite()` API executes create/update/delete operations atomically within one collection and remains available for compatibility. Its update operation replaces the full document. For new code, prefer `database.transactions.commit()`: it is the canonical write-set API, supports multiple collections, partial field updates, transforms, and version-checked mutations.

```dart
final result = await database.documents.batchWrite(
  collectionCode: 'products',
  operations: [
    BatchWriteDocumentOperation.create(
      key: 'product-003',
      data: {
        'name': 'Product Three',
        'price': 300,
      },
    ),
    BatchWriteDocumentOperation.update(
      documentId: existingDocument.id,
      key: existingDocument.key,
      data: {
        'name': 'Updated Product',
        'price': 200,
      },
      expectedVersion: existingDocument.version,
    ),
    BatchWriteDocumentOperation.delete(
      documentId: oldDocument.id,
      expectedVersion: oldDocument.version,
    ),
  ],
);

print(result.collectionCode);
```

Legacy batch limitations:

- Maximum 500 operations.
- Maximum aggregate JSON payload of 1 MiB.
- A document can only be targeted once per batch.
- Each update and delete requires an expected version.
- Results are returned only after transaction commit.
- Update replaces the complete document JSON and cannot apply field transforms.

The preferred `database.transactions.commit()` API has the same 500-operation and 1 MiB limits, but supports a single atomic write set across multiple collections in the Project. The backend resolves collection policies and index metadata in bounded bulk queries rather than issuing per-operation lookups.


## Realtime snapshots

`DocumentsService.watch` and `QueryService.watch` expose Firestore-style snapshot streams over the Project Database Realtime hub. The SDK first subscribes to the authorized SignalR group and then emits an initial HTTP snapshot. A document `404` produces `exists == false`; a `401` or `403` is emitted as an authorization error and closes that listener.

```dart
final productSubscription = database.documents
    .watch(collectionCode: 'products', documentId: productId)
    .listen((snapshot) {
  if (!snapshot.exists) return;
  final product = snapshot.data!;
});

final querySubscription = database.query
    .watch(QueryRequest(collectionCode: 'products', limit: 25))
    .listen((snapshot) {
  final products = snapshot.items;
});

// Cancel subscriptions when the screen or service is no longer needed.
await productSubscription.cancel();
await querySubscription.cancel();
await database.dispose();
```

Realtime notifications are invalidations, not document payloads. A direct document listener receives only metadata for the document it subscribed to. A collection/query listener receives only `eventId`, `projectId`, and `collectionCode`; it never receives document IDs, owners, versions, or document contents. After an invalidation, the SDK re-runs the original REST `get` or Query request, so current Security Rules, filters, sorting, and pagination remain server-authoritative. A query snapshot represents the requested page, not an unbounded live collection.

Listeners require a valid User JWT provider from `mebabl_auth`; public collection queries can set `publicApplication: true` to use the limited Public Application JWT. User subscriptions are validated against the active AccountSession and Security Stamp and revalidated by the hub every 30 seconds. On reconnect, group subscriptions are restored and a fresh snapshot is fetched. The SDK probes and repairs stale connections when the Flutter application resumes from the background. Call `await database.dispose()` before signing out or switching accounts, then create a new `MebablDatabaseService` after the next account has authenticated; do not retain a user-bound realtime connection across account changes.

Realtime delivery uses the transactional Outbox after the database transaction commits. Delivery is therefore eventually consistent, not synchronous with `SaveChanges`. Outbox delivery is at-least-once; the SDK deduplicates event IDs and document versions. A document reference can be watched before it exists only when the published `get` rule grants collection-wide access; owner-only rules cannot authorize an unknown document whose owner is not yet known. When optional offline persistence is enabled, local document changes and pending writes are also exposed through the offline streams; realtime listeners remain server-authoritative and do not turn the local cache into a complete live collection.

Deployment requirements:

- Map the backend hub at `/hubs/database` through a reverse proxy that supports WebSockets.
- For Flutter Web, add the exact application origin to `Cors:RealtimeAllowedOrigins`; do not use wildcard origins with credentials.
- A single API process can dispatch its own Outbox events without Redis when the API-hosted workers are enabled (`Workers:Enabled=true`, the default).
- If a dedicated Worker process dispatches Outbox events, configure Redis on that Worker and the API with the same connection string and `Redis:InstanceName`. The Worker now fails startup when no Redis backplane is configured, because otherwise it could mark Realtime Outbox events as processed without delivering them to API-connected clients.
- Configure the same Redis backplane on every API replica when running multiple API instances, and set `Redis:Required=true` to fail fast if the backplane is missing.

The Flutter transport dependency is pinned to `signalr_hub 2.3.0` pending Babilo's own Android, iOS, Web, and .NET 10 compatibility test matrix. The package metadata lists Android, iOS, Linux, macOS, Web, and Windows, but its published README reports server testing with ASP.NET Core 3.1 and 6; Babilo has not yet verified this package against the .NET 10 host. See the [package documentation](https://pub.dev/packages/signalr_hub).

## Current BaaS capability boundaries

This package exposes the Database capabilities currently implemented by the backend; it does not claim full Firestore feature parity. These are backend capability limits, not behaviors that the SDK can safely emulate locally:

- Database Security Rules V2 supports additive `allow` statements for operations and principals (`authenticated`, `public`, `owner`, selected `account` IDs, or selected `role` codes). It does not yet provide Firestore-style `request`/`resource` expressions, field-level validation, or conditional rule functions.
- Documents belong to a collection; nested subcollections and hierarchical document paths are not implemented.
- Query filters support scalar comparisons, string matching, `ArrayContains`, `ArrayContainsAny`, `In`, and `NotIn` on validated nested JSON object paths. Array containment uses the backend JSONB GIN index; composite B-tree indexes for nested scalar fields are managed from the Developer Console. Automatic missing-index diagnostics and arbitrary JSON-field sorting are not yet implemented.
- Sorting is limited to document metadata (`createdAt`, `updatedAt`, `key`, `version`). Arbitrary JSON-field sorting and field projection are not supported.
- Cursor pagination is available for the default stable order. Custom sorts currently use offset continuation.
- Partial nested-field updates and server-evaluated `increment`, `arrayUnion`, and `serverTimestamp` transforms are supported through `documents.updateFields()` and transaction create/update operations. `database.transactions.commit()` provides an optimistic atomic write set across multiple collections. `database.transactions.runTransaction()` adds server-validated read sets, read-before-write enforcement, read-only commits, and bounded automatic retry on version conflicts. It currently supports document reads by ID, not transaction-scoped query reads. The older `documents.batchWrite()` endpoint remains as a same-collection compatibility API and retains full-document replacement semantics for updates.
- The legacy `documents.list()` route loads the whole permitted collection. It is deprecated in the SDK; use query pagination for production-scale collections.
- Snapshot listeners are available through the Database SignalR hub. They use metadata-only invalidations followed by an authoritative HTTP re-read. Listener startup retries when the app is offline, and an optional local cache can emit cached/pending document snapshots.
- Offline persistence is optional and must be enabled by creating the service with `MebablDatabaseService.createWithOfflinePersistence()`. The local database is partitioned by Project + Account, persists exact query pages and documents, and keeps an ordered durable write queue. Reads use the server first; cache fallback is allowed only for transport/network failures, never as a fallback for an online 401/403 response.
- Offline create/update/partial-update/delete operations are optimistic. Their `Document` results and snapshots expose `isFromCache` and `hasPendingWrites`; the queue can be inspected through `pendingWrites()` and manually synchronized through `syncPendingWrites()`. Automatic synchronization is enabled by default when a connectivity signal is available.
- Offline query support first replays an exact query page cached online. If that exact page is unavailable, Phase 53.8 can evaluate filters, supported metadata sorts, key search, offset, and limit over documents already present in the local cache. Such an evaluated result is explicitly marked `isFromCache == true` and `isPartialCache == true`; it is not a complete server collection snapshot.
- Offline writes synchronize sequentially. A server version conflict is surfaced as a durable conflict instead of silently overwriting the server. Resolve it explicitly with `resolveWriteConflict(acceptServer)` or `resolveWriteConflict(keepLocal)`. A non-transient authorization/validation failure becomes a blocked queue entry and can be retried after the cause is corrected.
- Interactive `runTransaction()` requires a live server connection and is not queued offline. The callback may execute multiple times when a read version changes; do not send messages, charge payments, generate non-repeatable IDs outside the transaction context, or perform other external side effects inside it.
- Local Sembast data is not encrypted by default. Applications that persist sensitive data should provide an encrypted `SembastCodec` through `DatabaseOfflineOptions.codec`, and should call `clearOfflineData()` as part of the account sign-out/data-retention lifecycle. Offline cache is local device state and may be stale until the server is reachable again.
- `ServerTimestamp` is authoritative only after the server commit and subsequent refresh. During an offline optimistic write the SDK places a local UTC timestamp placeholder and marks the document as pending/from-cache.

These gaps require backend-first implementations and corresponding SDK contracts before Firebase-like APIs are exposed. The SDK will not simulate them locally or claim support when the backend does not provide the behavior.

## Interactive Transactions

Use `runTransaction()` when a write depends on values read from the server. All reads must happen before the first write. The SDK sends the read set (document IDs and versions) with the write set; the backend checks the complete read set and commits all writes atomically inside one PostgreSQL transaction.

```dart
final result = await database.transactions.runTransaction((transaction) async {
  final stock = await transaction.get(
    collectionCode: 'inventory',
    documentId: inventoryDocumentId,
  );

  if (stock == null || (stock.data['available'] as num? ?? 0) < 1) {
    throw StateError('Item is out of stock.');
  }

  transaction.update(
    collectionCode: 'inventory',
    document: stock,
    transforms: [DocumentFieldTransform.increment('available', -1)],
  );
  transaction.create(
    collectionCode: 'orders',
    key: orderKey,
    data: {'status': 'pending'},
    transforms: [DocumentFieldTransform.serverTimestamp('createdAt')],
  );

  return orderKey;
});
```

The callback is retried (up to `maxAttempts`, default 5) on server version conflicts. Do not perform external side effects inside the callback. A transaction can write to multiple collections in the same Project, but each document can be targeted only once in a transaction. Current transaction reads are by document ID; transaction query reads are not yet supported.

## Optional Offline Persistence

```dart
final database = await MebablDatabaseService.createWithOfflinePersistence(
  core: core,
  options: DatabaseOfflineOptions.forProjectAccount(
    projectId: projectId,
    accountId: accountId,
    // Supply an encrypted SembastCodec for sensitive local data.
  ),
);
```

The physical local database is always namespaced by the Project + Account scope. An optional `databaseName` changes only the friendly suffix; it cannot make two accounts share the same local database. The offline engine supports native Sembast storage and Web IndexedDB.

```dart
final document = await database.documents.create(
  collectionCode: 'notes',
  key: noteId,
  data: {'text': 'Draft'},
);

if (document.hasPendingWrites) {
  final result = await database.syncPendingWrites();
  // Inspect result.hasConflict / result.isBlocked / result.remaining.
}

final queued = await database.pendingWrites();
```

Use `database.offlineDocumentChanges` and `database.offlinePendingChanges` to observe local cache and queue changes. For a conflict, inspect the queued operation and explicitly choose `OfflineConflictResolution.acceptServer` or `OfflineConflictResolution.keepLocal`. Call `database.clearOfflineData()` or dispose the service as part of the account lifecycle; disposing closes the local database but does not erase it.

Offline reads use cached values only on transport failure. Exact cached query pages are preferred; if none exists, Phase 53.8 evaluates the query over currently cached documents and marks the result as partial. The SDK never falls back to local data for HTTP 401/403 authorization failures. Offline transaction callbacks are not supported. For sensitive data, pass an encrypted codec; the default local Sembast store is not encrypted.

## Security and Project Isolation

- `ProjectId` defines the database ownership and isolation boundary.
- Applications registered in the same Project share Project Database collections.
- Application identity authenticates the calling Application.
- User identity identifies the authenticated end user.
- Collection security policies determine permitted reads, queries, creates, updates, and deletes.
- A policy must be saved, validated, and published before it grants SDK access.
- Collection creation does not imply access; all operations are checked by the backend.
- Social, Chat, Media, Storage, and other platform services retain their own service-owned data models and do not duplicate their records in the generic Database.

The SDK never accepts a Collection GUID. It sends the stable collection code, and the backend resolves the internal Collection identifier using the authenticated Project context.

## Error Handling

Database operations can fail because of authentication, authorization, validation, concurrency conflicts, or network errors.

```dart
try {
  final document = await database.documents.get(
    collectionCode: 'products',
    documentId: documentId,
  );

  print(document.data);
} on MebablException catch (error) {
  // Stable fields are suitable for application behavior and diagnostics.
  print('Database error: ${error.serverCode ?? error.code}');
  print('HTTP status: ${error.statusCode}');
  print('Request ID: ${error.requestId}');
  print('Validation: ${error.validationErrors}');
}
```

## Related Packages

- `mebabl_core` — Shared HTTP transport, secure authentication modes, request correlation, and normalized API errors.
- `mebabl_auth` — User authentication services.
- `mebabl_database` — Project-scoped Database services.

## Repository

[https://github.com/aliMerdan110/Mebabl.Sdk](https://github.com/aliMerdan110/Mebabl.Sdk)

## License

This package is released under the MIT License.


## Query operators (Phase 53.8)

The SDK supports scalar comparisons and Firestore-style membership operations:

```dart
final page = await database.query.execute(
  QueryRequest(
    collectionCode: 'products',
    filters: [
      QueryFilter(
        field: 'tags',
        operator: QueryOperator.arrayContainsAny,
        value: ['featured', 'sale'],
      ),
      QueryFilter(
        field: 'status',
        operator: QueryOperator.inList,
        value: ['published', 'scheduled'],
      ),
      QueryFilter(
        field: 'shipping.city',
        operator: QueryOperator.equal,
        value: 'Najaf',
      ),
    ],
  ),
);
```

Supported membership operators are `arrayContains`, `arrayContainsAny`, `inList` (wire value `In`), and `notIn`. Each list accepts 1–10 scalar operands. The combined `In` / `ArrayContainsAny` disjunction expansion is limited to 30. `notIn` rejects null operands and does not match missing, null, array, or object fields.

Offline query evaluation only uses documents already cached on the device. When the exact query page is not cached, the SDK returns a partial-cache result (`isFromCache == true`, `isPartialCache == true`) and does not imply that the cache contains the whole collection. Authorization failures are never replaced by cached results.

The Backend Phase 53.8 migration creates a partial JSONB GIN index used by array-containment filters. Composite B-tree indexes remain managed from the Developer Console and support nested scalar field paths. Apply the backend migration before expecting the server-side array query performance index to be present.
