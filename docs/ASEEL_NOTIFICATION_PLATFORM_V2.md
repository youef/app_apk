# Al Ezz TV notification platform v2

This branch extends the in-app notification center with user preferences, rich release metadata, deduplication, a push outbox, APNs/FCM delivery, digest batching, and admin metrics.

## Database rollout

Apply migrations in order:

1. `20261211124305_netflix_style_release_notifications.sql`
2. `20261211124309_aseel_notification_platform_v2.sql`
3. `20261211124312_aseel_notification_admin_metrics.sql`
4. `20261211124315_aseel_notification_outbox_claim.sql`
5. `20261211124545_aseel_notification_dispatch_schedule.sql`

The v2 trigger only creates a release notification when an item first transitions into `status='published'` and `rights_status='approved'`. It supports movies, series, channels and episodes. The unique `(user_id,dedupe_key)` index prevents duplicate fan-out for the same item. Existing notification rows are retained.

## Edge Function deployment

Deploy `supabase/functions/aseel-notification-dispatch/index.ts` as `aseel-notification-dispatch`. Keep JWT verification enabled. Invoke it only from a trusted scheduled job using the Supabase service-role bearer token. Never expose the service-role key in an app, website, source file, or client log.

Configure these Edge Function secrets:

- `FCM_PROJECT_ID`
- `FCM_SERVICE_ACCOUNT_JSON` — the complete Firebase service-account JSON
- `APNS_TEAM_ID`
- `APNS_KEY_ID`
- `APNS_PRIVATE_KEY` — the APNs Auth Key PEM contents
- `APNS_BUNDLE_ID`
- `APNS_USE_SANDBOX` — `true` for development tokens, otherwise `false`

The dispatcher processes the outbox with retry/backoff, deactivates invalid device tokens, respects per-user quiet hours, and batches daily/weekly notifications into one push per device. Its digest window is 20:00–20:15 in each user's configured timezone. The five-minute Supabase Cron schedule is installed by the final migration. Confirm it is active in `cron.job`.

## Client integration still required for device pushes

The backend registration endpoint/table is `public.aseel_push_devices`; the iOS backend helper `Backend.registerPushDevice(...)` is available in `WatchPartyProfiles.swift`. The native app must still:
1. Enable the Push Notifications capability and configure APNs entitlement/provisioning.
2. Request notification permission at an appropriate point in onboarding/settings.
3. Register with APNs/FCM and send the returned device token to `registerPushDevice` after the user is authenticated.
4. Refresh the token on rotation and deactivate it on sign-out/device removal.
5. Handle notification taps and route the user to the matching content.

The Android TV app currently retains `minSdkVersion 19` for Android 4.4.4 devices and has no Firebase Messaging dependency. Its existing `EpisodeAlerts` worker now also checks approved new movies, series, channels and episodes every two hours while the app is active, using local Android notifications and a first-run baseline. This is a compatibility fallback, not background push delivery. If FCM is added, choose a token-registration implementation compatible with API 19 and verify the final dependency's minSdk before merging; do not silently raise the app's minimum Android version. Do not upload tokens until the user has opted in.

## Deep links and content navigation

The database stores routes such as `alezz://content/movie/{uuid}` and `alezz://notifications`. Register and handle the `alezz` URL scheme in the shipping iOS/Android applications, then resolve the UUID against the existing catalogue before opening content. Until that route handler is shipped, in-app cards remain readable but the push tap will not automatically navigate to a content detail screen.

## Preferences and analytics

`aseel_notification_preferences` controls content types, category IDs, personalization, immediate/daily/weekly/off delivery, push enablement, quiet hours and timezone. Users own their preference row under RLS. Category IDs can be populated by the account's preference UI when category selection is connected.

Admins can call `rpc/aseel_admin_notification_stats` with `p_days` (1–90) for daily created/unread counts and push sent/failed/pending counts. The function checks `aseel_admins.active` and rejects non-admin callers.

## Operational checks

- Verify the four catalog tables have the published/approved transitions and expected UUID IDs before applying migrations.
- Verify RLS remains enabled on user preferences and device tokens; the outbox is service-role only.
- Test a draft → approved/published transition for each item type and confirm exactly one notification per eligible user.
- Test preference opt-outs, type filters, category matching, quiet-hour crossing, daily/weekly digest windows, duplicate publish updates, expired tokens and retry behavior.
- APNs/FCM delivery is not live until valid provider credentials, platform entitlements and real device tokens are configured.
