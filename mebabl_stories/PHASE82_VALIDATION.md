# Phase 8.2 — Stories Integration Validation

- [x] Story API paths match `SdkStoriesController`.
- [x] Story creation sends `mediaAssetId`, `caption`, and `audience`.
- [x] Story media uploads go through Project Media (`mebabl_storage 2.3.0`).
- [x] Upload visibility is set to `Unlisted`, as required by the backend.
- [x] Upload flow waits for processing and validates media kind, size, and duration.
- [x] Story playback requests short-lived delivery links through Storage SDK.
- [x] Permanent `mediaContentUrl` model dependency removed.
- [x] Story deletion does not implicitly delete a shared MediaAsset.
- [ ] `flutter analyze` — run in the consuming Flutter workspace.
- [ ] `flutter test` — run in the consuming Flutter workspace.

- [ ] Verify Story audience and delivery authorization against the applied Phase 57 Account-scoped Social Privacy and Project-scoped Social Graph migrations.
- [ ] Confirm the Phase 57.8 migration/model snapshot state before declaring full backend compatibility.
