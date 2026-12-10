# Al Ezz TV — Full Repair Program

Branch: `ios-native-swiftui-v1`
Policy: **No iOS, Android, simulator, APK, IPA, archive, or release build until every repair phase is complete and reviewed.**

This document is a source-level work tracker. A checked item means the source change was committed; it does not mean it has been compiled, deployed, or verified on a device.

## Phase 0 — Freeze builds and protect production

- [x] Make iOS native IPA workflow manual-only.
- [x] Make legacy iOS simulator and device IPA workflows manual-only.
- [x] Make Android APK, signed release, Huidi legacy, preview, and emulator smoke workflows manual-only.
- [x] Keep production Supabase untouched while migration history is inconsistent.
- [ ] Before final release, confirm every remaining workflow that can build or publish is still disabled.

## Phase 1 — Authentication and session reliability

- [x] Track access-token expiry and refresh before expiry.
- [x] Share one in-flight refresh operation across concurrent requests.
- [x] Preserve saved credentials after temporary network/server failures.
- [x] Prevent an in-flight refresh from restoring a session after sign-out.
- [x] Distinguish an invalid refresh token from invalid username/password.
- [x] Fix restored-session device registration to use the refreshed access token.
- [ ] Add a 401 retry-once policy to idempotent API calls only.
- [ ] Review sign-out versus in-flight refresh races.
- [ ] Verify token storage and session behavior across app restart and account revocation.

## Phase 2 — Watch Party correctness and security

- [x] Restore persisted playback position when a room player is created.
- [x] Fetch the newest 100 chat messages and display them chronologically.
- [x] Add a stable device identifier stored in Keychain.
- [x] Add per-device presence records while keeping one account-level participant row.
- [x] Keep a user's city when a heartbeat has no city value.
- [x] Release the host playback lease when its controlling device leaves.
- [x] Add host playback lease to avoid conflicting controls from two devices on one account.
- [x] Serialize room-capacity checks by locking the room row.
- [x] Reject new chat messages after room expiry/closure.
- [x] Add server-side message throttling and server timestamps.
- [x] End-room operation clears member/device presence and playback lease.
- [x] Add non-rotating invite links; closing a room revokes all room invites.
- [x] Add supporting indexes for watch-party foreign keys.
- [x] Keep the user's session list scoped to rooms where that authenticated user is a member.
- [x] Pause local playback on background; host publishes a paused room state.
- [x] UI labels polling honestly as automatic refresh rather than realtime.
- [ ] Add cursor-based chat history pagination beyond the newest 100 messages.
- [ ] Replace 5-second polling with Supabase Realtime where reliable; retain polling fallback.
- [ ] Add explicit reconnect/loading states and retry backoff.
- [ ] Add per-invite revocation and optional invite expiry controls.
- [ ] Test host handoff, multiple devices, app termination, expired rooms, and simultaneous joins on a disposable backend.

## Phase 3 — Supabase migration integrity (release blocker)

- [x] Compare production migration history against branch files.
- [x] Check migration filenames for duplicate version identifiers.
- [x] Document the observed 68-production / 20-local mismatch.
- [x] Ensure local migration version identifiers are unique.
- [x] Define the non-recursive membership helper before initial RLS policies in the fresh-install migration.
- [x] Align the fresh-install profile cap to four in a later migration.
- [ ] Recover the 67 production migration files missing from this branch from an authoritative source.
- [ ] Resolve the 19 local migration versions absent from production history.
- [ ] Compare every recovered migration with the live schema, grants, policies, indexes, and functions.
- [ ] Reconstruct and test a clean disposable database from the complete migration chain.
- [ ] Only after review, prepare a separately approved production rollout. Do not use `db reset` or blindly push.

## Phase 4 — iOS media, storage, and release reliability

- [x] Filter auto-update discovery to stable `ios-build-*` releases.
- [x] Reject insecure media download redirects.
- [x] Add per-file and total download-library size caps.
- [x] Exclude downloads from device backup and apply file protection.
- [x] Strip signed URL query strings from saved download metadata.
- [ ] Add download concurrency coordination and orphan-file cleanup.
- [ ] Review player lifecycle, AirPlay, PiP, background audio, and landscape fullscreen on devices.
- [ ] Split large SwiftUI source files into focused views/services after behavior stabilizes.
- [ ] Add unit/UI test targets and pin Swift package dependencies.

## Phase 5 — Android and web security

- [x] Use API-19-compatible AES-128 encryption with separate HMAC-SHA256 key material in the legacy Android session encryption change.
- [x] Align Android decrypt offsets and key lengths with the AES-128/HMAC key split.
- [ ] Review Android KeyStore key lifecycle, backup exclusion, and migration of existing encrypted sessions.
- [ ] Review web customer-token persistence; move to server-managed HttpOnly cookies/BFF before claiming XSS-resistant session storage.
- [ ] Add/verify CSP, safe DOM rendering, and strict origin/CSRF protections for customer-auth routes.
- [ ] Audit admin and customer endpoints for rate limits, authorization, and information leakage.

## Phase 6 — Final verification (only after all previous phases)

- [ ] Run static source and migration review.
- [ ] Run disposable-database migration tests.
- [ ] Run iOS unit/UI tests and Android compatibility tests.
- [ ] Review all CI workflows and explicitly authorize the first build.
- [ ] Build candidates only after approval, then test on physical iPhone and Android TV devices.
- [ ] Verify signing, installation, update/rollback, and release artifacts before publishing.

## Current safety status

- Production Supabase migrations added during this repair have **not** been applied.
- No build or packaging was intentionally started during this repair phase.
- A source commit is not proof of compilation or runtime correctness.
