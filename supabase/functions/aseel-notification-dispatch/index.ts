import { createClient } from "https://esm.sh/@supabase/supabase-js@2";
import { SignJWT, importPKCS8 } from "npm:jose@5.9.6";

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

type Device = { id: string; provider: "apns" | "fcm"; push_token: string; platform: string };
type NotificationRow = {
  id: string; user_id: string; title: string; body: string | null;
  deep_link: string | null; poster_url: string | null; item_type: string | null; item_id: string | null;
};
type Preference = {
  delivery_mode: "immediate" | "daily" | "weekly" | "off";
  push_enabled: boolean; quiet_hours_start: string | null;
  quiet_hours_end: string | null; timezone: string;
};

function localClock(timeZone: string) {
  const now = new Date();
  const parts = new Intl.DateTimeFormat("en-GB", {
    timeZone, weekday: "short", hour: "2-digit", minute: "2-digit", hourCycle: "h23",
  }).formatToParts(now);
  const part = (type: string) => parts.find(p => p.type === type)?.value ?? "";
  return { weekday: part("weekday"), minutes: Number(part("hour")) * 60 + Number(part("minute")) };
}
function inQuietHours(pref: Preference) {
  if (!pref.quiet_hours_start || !pref.quiet_hours_end) return false;
  const clock = localClock(pref.timezone || "Asia/Riyadh");
  const parse = (v: string) => {
    const [h, m] = v.split(":").map(Number);
    return h * 60 + m;
  };
  const start = parse(pref.quiet_hours_start), end = parse(pref.quiet_hours_end);
  if (start === end) return false;
  return start < end
    ? clock.minutes >= start && clock.minutes < end
    : clock.minutes >= start || clock.minutes < end;
}
function isDeliveryWindow(pref: Preference) {
  if (pref.delivery_mode === "immediate") return true;
  const clock = localClock(pref.timezone || "Asia/Riyadh");
  // Scheduled invocation every 15 minutes. Digest sends once in the evening.
  const evening = clock.minutes >= 20 * 60 && clock.minutes < 20 * 60 + 15;
  if (pref.delivery_mode === "daily") return evening;
  if (pref.delivery_mode === "weekly") return clock.weekday === "Sun" && evening;
  return false;
}


function zonedLocalToUtc(year: number, month: number, day: number, hour: number, minute: number, timeZone: string) {
  const target = Date.UTC(year, month - 1, day, hour, minute);
  let guess = target;
  for (let i = 0; i < 3; i++) {
    const parts = new Intl.DateTimeFormat("en-GB", {
      timeZone, year: "numeric", month: "2-digit", day: "2-digit",
      hour: "2-digit", minute: "2-digit", hourCycle: "h23",
    }).formatToParts(new Date(guess));
    const get = (type: string) => Number(parts.find(p => p.type === type)?.value || 0);
    const represented = Date.UTC(get("year"), get("month") - 1, get("day"), get("hour"), get("minute"));
    guess += target - represented;
  }
  return new Date(guess);
}
function nextDigestAt(pref: Preference) {
  const timeZone = pref.timezone || "Asia/Riyadh";
  const now = new Date();
  const parts = new Intl.DateTimeFormat("en-GB", {
    timeZone, year: "numeric", month: "2-digit", day: "2-digit",
    weekday: "short", hour: "2-digit", minute: "2-digit", hourCycle: "h23",
  }).formatToParts(now);
  const get = (type: string) => parts.find(p => p.type === type)?.value || "";
  const year = Number(get("year")), month = Number(get("month")), day = Number(get("day"));
  const minutes = Number(get("hour")) * 60 + Number(get("minute"));
  let delta = 0;
  if (pref.delivery_mode === "weekly") {
    const days = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"];
    delta = (7 - days.indexOf(get("weekday"))) % 7;
    if (delta === 0 && minutes >= 20 * 60 + 15) delta = 7;
  } else if (minutes >= 20 * 60 + 15) {
    delta = 1;
  }
  const date = new Date(Date.UTC(year, month - 1, day + delta));
  return zonedLocalToUtc(date.getUTCFullYear(), date.getUTCMonth() + 1, date.getUTCDate(), 20, 0, timeZone);
}

let fcmAccessToken: string | null = null;
let fcmTokenExpiry = 0;
async function getFcmAccessToken() {
  if (fcmAccessToken && Date.now() < fcmTokenExpiry - 60_000) return fcmAccessToken;
  const raw = Deno.env.get("FCM_SERVICE_ACCOUNT_JSON");
  if (!raw) throw new Error("FCM_SERVICE_ACCOUNT_JSON is not configured");
  const account = JSON.parse(raw);
  const key = await importPKCS8(account.private_key, "RS256");
  const now = Math.floor(Date.now() / 1000);
  const assertion = await new SignJWT({ scope: "https://www.googleapis.com/auth/firebase.messaging" })
    .setProtectedHeader({ alg: "RS256", typ: "JWT" })
    .setIssuer(account.client_email)
    .setSubject(account.client_email)
    .setAudience("https://oauth2.googleapis.com/token")
    .setIssuedAt(now).setExpirationTime(now + 3600).sign(key);
  const response = await fetch("https://oauth2.googleapis.com/token", {
    method: "POST", headers: { "content-type": "application/x-www-form-urlencoded" },
    body: new URLSearchParams({ grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer", assertion }),
  });
  const data = await response.json();
  if (!response.ok) throw new Error(data.error_description || "FCM OAuth token request failed");
  fcmAccessToken = data.access_token;
  fcmTokenExpiry = Date.now() + Number(data.expires_in || 3600) * 1000;
  return fcmAccessToken;
}
async function sendFcm(device: Device, row: NotificationRow) {
  const projectId = Deno.env.get("FCM_PROJECT_ID");
  if (!projectId) throw new Error("FCM_PROJECT_ID is not configured");
  const token = await getFcmAccessToken();
  const response = await fetch(`https://fcm.googleapis.com/v1/projects/${projectId}/messages:send`, {
    method: "POST", headers: { authorization: `Bearer ${token}`, "content-type": "application/json" },
    body: JSON.stringify({ message: {
      token: device.push_token,
      notification: { title: row.title, body: row.body || "أضيف محتوى جديد إلى العز TV" },
      data: { deep_link: row.deep_link || "", item_type: row.item_type || "", item_id: row.item_id || "", poster_url: row.poster_url || "" },
      android: { priority: "HIGH", notification: { channel_id: "new_releases", sound: "default" } },
    } }),
  });
  const data = await response.json();
  if (!response.ok) throw new Error(data.error?.message || "FCM delivery failed");
}
async function sendApns(device: Device, row: NotificationRow) {
  const team = Deno.env.get("APNS_TEAM_ID"), keyId = Deno.env.get("APNS_KEY_ID");
  const bundle = Deno.env.get("APNS_BUNDLE_ID"), privateKey = Deno.env.get("APNS_PRIVATE_KEY");
  if (!team || !keyId || !bundle || !privateKey) throw new Error("APNs secrets are not fully configured");
  const key = await importPKCS8(privateKey.replace(/\\n/g, "\n"), "ES256");
  const now = Math.floor(Date.now() / 1000);
  const jwt = await new SignJWT({}).setProtectedHeader({ alg: "ES256", kid: keyId })
    .setIssuer(team).setIssuedAt(now).sign(key);
  const host = Deno.env.get("APNS_USE_SANDBOX") === "true"
    ? "https://api.sandbox.push.apple.com" : "https://api.push.apple.com";
  const response = await fetch(`${host}/3/device/${device.push_token}`, {
    method: "POST",
    headers: { authorization: `bearer ${jwt}`, "apns-topic": bundle, "apns-push-type": "alert", "apns-priority": "10", "content-type": "application/json" },
    body: JSON.stringify({ aps: { alert: { title: row.title, body: row.body || "أضيف محتوى جديد إلى العز TV" }, sound: "default" },
      deep_link: row.deep_link || "", item_type: row.item_type || "", item_id: row.item_id || "", poster_url: row.poster_url || "" }),
  });
  if (!response.ok) throw new Error(`APNs delivery failed (${response.status}): ${await response.text()}`);
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  if (req.method !== "POST") return new Response("Method not allowed", { status: 405, headers: cors });
  const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  const supabaseUrl = Deno.env.get("SUPABASE_URL");
  if (!serviceKey || !supabaseUrl) {
    return new Response("Server configuration error", { status: 500, headers: cors });
  }
  const supabase = createClient(supabaseUrl, serviceKey, { auth: { persistSession: false } });
  const dispatchSecret = req.headers.get("x-notification-secret") || "";
  if (!dispatchSecret) return new Response("Unauthorized", { status: 401, headers: cors });
  const { data: authorized, error: authorizationError } = await supabase.rpc(
    "aseel_verify_notification_dispatch_secret", { p_secret: dispatchSecret },
  );
  if (authorizationError || authorized !== true) {
    return new Response("Unauthorized", { status: 401, headers: cors });
  }
  const { data: queue, error: queueError } = await supabase.rpc("aseel_claim_notification_outbox", { p_limit: 100 });
  if (queueError) return Response.json({ error: queueError.message }, { status: 500, headers: cors });

  let sent = 0, deferred = 0, failed = 0, skipped = 0;
  const processedJobs = new Set<string>();
  for (const job of queue || []) {
    if (processedJobs.has(job.id)) continue;
    const { data: prefRow } = await supabase.from("aseel_notification_preferences")
      .select("delivery_mode,push_enabled,quiet_hours_start,quiet_hours_end,timezone")
      .eq("user_id", job.user_id).maybeSingle();
    const pref: Preference = prefRow || { delivery_mode: "immediate", push_enabled: true, quiet_hours_start: null, quiet_hours_end: null, timezone: "Asia/Riyadh" };
    const batch = pref.delivery_mode === "immediate"
      ? [job]
      : (queue || []).filter((candidate: { id: string; user_id: string }) => candidate.user_id === job.user_id);
    const batchIDs = batch.map((entry: { id: string }) => entry.id);
    batchIDs.forEach((id: string) => processedJobs.add(id));
    if (pref.delivery_mode === "off" || !pref.push_enabled) {
      await supabase.from("aseel_notification_outbox").update({ status: "cancelled" }).in("id", batchIDs);
      skipped += batch.length; continue;
    }
    if (inQuietHours(pref) || !isDeliveryWindow(pref)) {
      const availableAt = pref.delivery_mode === "immediate"
        ? new Date(Date.now() + 15 * 60 * 1000).toISOString()
        : nextDigestAt(pref).toISOString();
      await supabase.from("aseel_notification_outbox").update({
        status: "pending", locked_at: null, attempts: Math.max(0, job.attempts - 1), available_at: availableAt,
      }).in("id", batchIDs);
      deferred += batch.length; continue;
    }

    const { data: rows } = await supabase.from("aseel_notifications")
      .select("id,user_id,title,body,deep_link,poster_url,item_type,item_id")
      .in("id", batch.map((entry: { notification_id: string }) => entry.notification_id));
    const notices = rows || [];
    if (!notices.length) {
      await supabase.from("aseel_notification_outbox").update({ status: "cancelled" }).in("id", batchIDs);
      skipped += batch.length; continue;
    }
    const row: NotificationRow = pref.delivery_mode === "immediate"
      ? notices[0] as NotificationRow
      : {
          id: "digest", user_id: job.user_id,
          title: pref.delivery_mode === "weekly" ? "ملخصك الأسبوعي من العز TV" : "ملخصك اليومي من العز TV",
          body: `لديك ${notices.length} إضافات جديدة: ${notices.slice(0, 4).map((notice: NotificationRow) => notice.title).join("، ")}`,
          deep_link: "alezz://notifications", poster_url: notices[0].poster_url,
          item_type: null, item_id: null,
        };
    const { data: devices } = await supabase.from("aseel_push_devices")
      .select("id,provider,push_token,platform").eq("user_id", job.user_id).eq("active", true);
    if (!devices?.length) {
      await supabase.from("aseel_notification_outbox").update({ status: "cancelled", last_error: "No active push devices; in-app notification remains available." }).in("id", batchIDs);
      skipped += batch.length; continue;
    }
    const hasFcmCredentials = Boolean(Deno.env.get("FCM_PROJECT_ID") && Deno.env.get("FCM_SERVICE_ACCOUNT_JSON"));
    const hasApnsCredentials = Boolean(Deno.env.get("APNS_TEAM_ID") && Deno.env.get("APNS_KEY_ID") && Deno.env.get("APNS_BUNDLE_ID") && Deno.env.get("APNS_PRIVATE_KEY"));
    const missingProviderCredentials = (devices as Device[]).some(device =>
      device.provider === "fcm" ? !hasFcmCredentials : !hasApnsCredentials
    );
    if (missingProviderCredentials) {
      await supabase.from("aseel_notification_outbox").update({
        status: "pending", locked_at: null, attempts: Math.max(0, job.attempts - 1),
        available_at: new Date(Date.now() + 15 * 60 * 1000).toISOString(),
        last_error: "Waiting for the registered push provider credentials.",
      }).in("id", batchIDs);
      deferred += batch.length; continue;
    }
    const errors: string[] = [];
    for (const device of devices as Device[]) {
      try {
        if (device.provider === "fcm") await sendFcm(device, row);
        else await sendApns(device, row);
      } catch (error) {
        const message = error instanceof Error ? error.message : String(error);
        errors.push(message);
        if (/UNREGISTERED|NotRegistered|BadDeviceToken|DeviceTokenNotForTopic/i.test(message)) {
          await supabase.from("aseel_push_devices").update({ active: false }).eq("id", device.id);
        }
      }
    }
    if (errors.length === 0) {
      await supabase.from("aseel_notification_outbox").update({ status: "sent", sent_at: new Date().toISOString(), last_error: null }).in("id", batchIDs);
      sent += batch.length;
    } else {
      const attempts = job.attempts;
      await supabase.from("aseel_notification_outbox").update({
        status: attempts >= 8 ? "failed" : "pending",
        available_at: new Date(Date.now() + Math.min(3600, 2 ** attempts * 30) * 1000).toISOString(),
        last_error: errors.join(" | ").slice(0, 1500),
      }).in("id", batchIDs);
      failed += batch.length;
    }
  }
  return Response.json({ processed: queue?.length || 0, sent, deferred, failed, skipped }, { headers: cors });
});
