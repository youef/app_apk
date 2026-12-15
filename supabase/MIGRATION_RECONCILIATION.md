# Supabase migration reconciliation — repair blocker

Last compared: 2026-12-10
Production project: `qyzmlwtvzzgooccqxglq` (`smart-tv-plus`)
Application branch: `ios-native-swiftui-v1`

## Observed drift

- Production migration history contains **68** applied versions.
- The application branch contains **21** SQL migration files.
- Only **1** local migration version matches a production history version.
- **67** production versions are absent from the branch's local migration filenames.
- **20** local migration versions are not present in production history.

This is not a cosmetic naming difference. The branch's files cannot currently reproduce the production database from an empty database, and the production migration history cannot be safely reconciled by blindly running `supabase db push`.

Examples of production-only migrations include the watch-party foundation, membership/RLS hardening, analytics, active-subscription checks, profile limit enforcement, and later watch-party lifecycle changes. The branch contains some similarly purposed files with different version numbers and/or definitions. For example, the branch foundation migration currently enforces six viewer profiles while production enforces four.

## Safety rules until reconciliation is complete

1. Do **not** run `supabase db push` against production.
2. Do **not** run `supabase db reset` against production.
3. Do **not** mark missing migrations as applied merely to silence the CLI.
4. Do **not** replace the production migration history with the branch's 20-file list.
5. Do **not** apply the new watch-party migrations to production until the full migration chain is reconciled and the SQL has been validated against a disposable database.

## Recovery sequence

1. Recover original SQL for every production migration from Git history, repository backups, CI artifacts, or an authoritative schema export.
2. Match each recovered file to its exact production version and name.
3. Compare the SQL definitions with the live production schema; do not assume that a filename match proves schema equivalence.
4. Resolve the branch's duplicate/out-of-order versions and the four-profile/fresh-install differences.
5. Build a clean disposable database from the reconstructed migration chain and verify that it reaches the same schema, functions, policies, indexes, and grants as production.
6. Only after a reviewed schema diff is clean, plan a controlled production rollout for the new watch-party hardening migrations.

## New work in this branch

The repair migrations are deliberately versioned after the latest observed production migration (`20261209010451`):

- `20261210000100_watch_party_device_presence_and_capacity_hardening.sql` — per-device presence, host playback lease, safe capacity checks, and active-room chat policy.
- `20261210000200_watch_party_non_rotating_invites.sql` — multiple share links without invalidating earlier invitations.
- `20261210000300_tighten_security_definer_execute_grants.sql` — restrict client execution of trigger-only/security-definer routines.
- `20261210000400_enforce_four_viewer_profiles.sql` — align fresh-install profile limit with production.
- `20261210000500_watch_party_message_rate_limit.sql` — server-side message throttling and active-room guard.
- `20261210000600_watch_party_foreign_key_indexes.sql` — indexes for watch-party foreign keys flagged by the performance advisor.
- `20261215000100_watch_party_privacy_moderation_moments.sql` — per-action room permissions, locked/manual admission, revocable invite rotation, room moderation and reporting, rate-limited chat reactions linked to playback positions, and shared playback moments.

The base watch-party migration was also corrected to use a non-recursive membership helper. These are source files only. They have **not** been applied to production.
