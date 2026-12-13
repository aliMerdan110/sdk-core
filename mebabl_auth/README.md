# mebabl_auth

Flutter Account-authentication package for Babilo Platform. Requires
`mebabl_core: ^1.6.1`.

## Initialize

```dart
await MebablCore.initialize();
final auth = MebablAuthService(core: MebablCore.instance);
await auth.initialize();
```

Create one `MebablAuthService` for the configured `MebablCore` instance. Dispose it before replacing the service.

## Register and sign in

Registration creates a user session on the backend and returns both tokens.
No separate login call is required after successful registration.

```dart
final result = await auth.register(
  email: 'user@example.com',
  username: 'user',
  password: 'strong-password',
);

// Sign in with email.
final emailLogin = await auth.login(
  email: 'user@example.com',
  password: 'strong-password',
);

// Or sign in with the username reserved in this Application.
final usernameLogin = await auth.login(
  username: 'user',
  password: 'strong-password',
);

// Generic login forms may use `identifier` for either value.
final login = await auth.login(
  identifier: 'user-or-email',
  password: 'strong-password',
);
```

The service stores the access/refresh-token pair in secure storage scoped to the configured Application/platform and hydrates `currentUser` from `/api/sdk/auth/me`. The server owns the Account session in the Project and binds each session to the Application that issued it.

## Identity

`currentUser.accountId` is the canonical identity across the Project. `currentUser.applicationUserId` is the Application-specific projection ID. The old `currentUser.userId` getter remains as a deprecated compatibility alias for `applicationUserId`; do not use it as the cross-Application identity.

Email is unique across the Project. Username is an additional sign-in identifier scoped to the configured Application: the same username may be used by a different Account in another Application of the same Project, and the same Account may have a different sign-in username in each Application. Two Accounts cannot use the same username in one Application. The backend resolves the Application username projection and then authenticates its canonical `accountId`. Use `accountId` as the cross-Application identity; never use `username` as the identity key.

## Session

```dart
final user = auth.currentUser;
final changes = auth.authStateChanges;
final events = auth.authStateEvents;
final isSignedIn = await auth.isAuthenticated();
await auth.reload();
await auth.logout();
```

## Password and email operations

```dart
await auth.forgotPassword(email: 'user@example.com');
await auth.resetPassword(token: token, newPassword: 'new-password');
await auth.verifyEmail(token: token);
await auth.resendVerificationEmail();
await auth.changePassword(
  currentPassword: 'old-password',
  newPassword: 'new-password',
);

// Password changes and password resets revoke the Project Account's
// active sessions on the backend, so this SDK clears the local session.
// Sign in again with the new password.
```

## Authentication routing

The service explicitly selects Core's `MebablAuthMode` for each request:

- Application JWT: register, login, forgot password.
- No JWT: refresh, reset password, verify email.
- User JWT: current user, logout, change password, resend verification email.

`MebablCore` obtains the public Application JWT using the configured API key.
No API secret is stored in this Flutter package.

## Notes

- Refresh-token rotation is performed through `/api/sdk/auth/refresh`. The request is anonymous because the opaque refresh token is the credential for this operation; the backend validates and rotates its stored hash atomically.
- Logout sends the active refresh token with the User JWT to `/api/sdk/auth/logout`; the backend revokes only the matching Project Account session for the current Application.
- Concurrent automatic refresh requests share one in-flight operation.
- A definitive `401` from refresh clears the local user session. Network and
  server errors do not automatically erase stored credentials.
- Password change and password reset clear the local session because the
  backend revokes all active sessions belonging to the Project Account.
- In-flight refresh operations are guarded against overwriting a newer sign-in
  or restoring credentials after a local session clear.
- Session initialization and `reload()` discard stale `/me` responses when a
  newer sign-in or sign-out has started. Logout, password change, and password
  reset only clear the local session generation that initiated the operation.
- `isAuthenticated()` checks the locally stored access token and refreshes it
  when expired. The backend remains authoritative for revoked sessions and
  permissions; a cached, unexpired token is not proof that the server still
  accepts the session.
- `dispose()` removes this service's User JWT provider and closes its state
  stream. It does not delete persisted tokens.

## Client boundaries

Each Core instance is configured for one client Application/platform. Applications belonging to the same Project share Account identity on the backend, while local access/refresh tokens are stored separately for each Application projection.


`AuthUser.emailVerified` reflects the canonical Project Account verification state returned by the `/api/sdk/auth/me` endpoint.


## API diagnostics

Authentication requests use Core's API-origin-scoped request correlation. When an API request fails, catch `MebablException` and use `serverCode` for stable error classification and `requestId` when reporting a failure. Do not branch on localized `message` text.
