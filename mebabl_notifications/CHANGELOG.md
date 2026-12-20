## 1.3.4

- Align Firebase dependencies with FlutterFire BoM 5.3.0 (`firebase_core ^5.3.0`, `firebase_messaging ^17.2.0`).
- Raise minimum SDK requirements to Dart 3.12 and Flutter 3.44 for the selected Firebase versions.

## 1.3.3

- Upgrade `mebabl_core` to `^1.6.2` and `flutter_secure_storage` to `^10.3.1` to align notification device-id persistence with the current secure-storage dependency graph used by `file_picker` 13.6.x.
- Preserve the existing injectable `FlutterSecureStorage` API and notification registration behavior.

## 1.3.2

- Updated the minimum Core package dependency to `mebabl_core ^1.6.1`.
- Exported the typed quiet-hours and Web Push public-key models.
- Added typed quiet-hours and Web Push public-key convenience methods while retaining existing map-based methods.
- Derived `hasMore` for array-based offset/limit inbox responses.
- Accepted `devices` and `installations` response envelopes.
- Removed generated local build and IDE artifacts from the published package.

# Changelog

## 1.2.0

- Add device listing, quiet-hours policies, Web Push key retrieval, and browser subscription registration.
- Parse priority, category, locale, and aggregated notification counts from the backend inbox DTO.
- Expose device app version and registration timestamps.
- Explicitly reject the legacy archive API because the backend has no notification archive endpoint.

## 1.0.3

- Keep the exported `getRegisteredDeviceId()` API for restoring and revoking device registrations.
- Resolve the package analyzer's `prefer_final_locals` notice.


## 1.0.2

- Persist the server device-registration ID in secure storage after successful registration.
- Expose `getRegisteredDeviceId()` so the host app can restore push state and revoke the registration before logout.
- Clear the persisted device-registration ID after successful revocation.
- Restrict device registration to Android, iOS and web; unsupported desktop targets now return an explicit error.


## 1.0.1

- Align the inbox request with the deployed `offset` / `limit` contract and support the backend's JSON-array response.
- Parse backend category preferences and serialize the category-list update contract.
- Serialize concurrent SignalR connection attempts and clean up failed starts before retrying.
- Initialize the default Firebase app on first device registration when platform-native Firebase configuration is present.
