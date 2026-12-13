## 1.4.0

- Updated the minimum `mebabl_core` dependency to `^1.6.1`, matching the published Core package.
- Verified the SDK auth routes, payload fields, response identifiers, and JWT modes against the current `SdkAuthController` and its request/response contracts.
- Hardened session initialization and reload against stale `/me` responses overwriting or clearing a newer sign-in.
- Bound logout to the session generation that initiated it, preventing a delayed logout from clearing a newer local session.
- Prevented a delayed secure-storage clear from publishing a signed-out state after a newer sign-in has completed.

## 1.3.5

- Updated the Core dependency to `^1.5.0` to use the unified API error, request-correlation, and backend URL-resolution contracts.
- Authentication service behavior and endpoint payloads remain unchanged.

## 1.3.4

- Parse and expose the canonical Project Account email-verification state (`emailVerified`) returned by `/api/sdk/auth/me`.

## 1.3.3

- Updated the Core dependency to `^1.4.1`.
- Clear the local Account session after password change or password reset because the backend revokes all Project sessions for that Account.
- Serialize token-storage mutations and reject stale refresh responses so a late refresh cannot restore credentials after logout or a newer sign-in.
- Validate canonical Account and Application projection identifiers when parsing the current-user response.

## 1.3.2

- Added sign-in using either email or Application-scoped username.
- Added the `identifier` request field while preserving `login(email:)` source compatibility.
- Kept Account identity and session storage independent of the selected login identifier.

## 1.3.1

- Clarified that usernames are non-unique profile metadata at both Project and Application scope; email remains the current login identifier.

## 1.3.0

- Made `accountId` the documented canonical identity and added `applicationUserId` as the explicit Application projection identifier.
- Retained `userId` as a deprecated compatibility alias for existing applications and API responses.
- Documented email-based sign-in and Project Account semantics.

# Changelog

## 1.1.0

- Updated the dependency to `mebabl_core ^1.2.0`.
- Applied explicit Application, User, and unauthenticated request modes to all SDK auth endpoints.
- Removed the legacy interceptor registration flow and registered the service as Core's User JWT provider.
- Implemented shared refresh-token rotation with a concurrency guard and stale-token recheck.
- Kept local credentials after network and server failures; clear the session after a definitive refresh-token `401`.
- Added current-user state events while retaining the existing `authStateChanges` stream.
- Added required-field validation for login and refresh responses.
- Added tests for request/response models and user parsing.
