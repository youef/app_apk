const SUPABASE_URL = Deno.env.get("SUPABASE_URL") ?? "";
const SERVICE_ROLE_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";
const HEADERS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, apikey, content-type, x-client-info",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
  "Content-Type": "application/json; charset=utf-8",
};

function respond(error: string, status: number) {
  return new Response(JSON.stringify({ error }), { status, headers: HEADERS });
}

Deno.serve(async (request) => {
  if (request.method === "OPTIONS") return new Response(null, { status: 204, headers: HEADERS });
  if (request.method !== "POST") return respond("METHOD_NOT_ALLOWED", 405);
  if (!SUPABASE_URL || !SERVICE_ROLE_KEY) return respond("SERVICE_UNAVAILABLE", 503);

  const authorization = request.headers.get("authorization") ?? "";
  if (!/^Bearer\s+\S+$/i.test(authorization)) return respond("UNAUTHENTICATED", 401);

  try {
    const userResponse = await fetch(`${SUPABASE_URL}/auth/v1/user`, {
      headers: { apikey: SERVICE_ROLE_KEY, Authorization: authorization },
      signal: AbortSignal.timeout(8000),
    });
    if (userResponse.status === 401 || userResponse.status === 403) return respond("UNAUTHENTICATED", 401);
    if (!userResponse.ok) return respond("AUTH_SERVICE_UNAVAILABLE", 503);

    const user = await userResponse.json();
    const userID = String(user.id ?? "");
    if (!/^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(userID)) {
      return respond("UNAUTHENTICATED", 401);
    }

    const reportsResponse = await fetch(
      `${SUPABASE_URL}/rest/v1/aseel_playback_reports?user_id=eq.${encodeURIComponent(userID)}`,
      {
        method: "DELETE",
        headers: {
          apikey: SERVICE_ROLE_KEY,
          Authorization: `Bearer ${SERVICE_ROLE_KEY}`,
          Prefer: "return=minimal",
        },
        signal: AbortSignal.timeout(8000),
      },
    );
    if (!reportsResponse.ok) return respond("ACCOUNT_DATA_CLEANUP_FAILED", 503);

    const deletionResponse = await fetch(
      `${SUPABASE_URL}/auth/v1/admin/users/${encodeURIComponent(userID)}`,
      {
        method: "DELETE",
        headers: { apikey: SERVICE_ROLE_KEY, Authorization: `Bearer ${SERVICE_ROLE_KEY}` },
        signal: AbortSignal.timeout(8000),
      },
    );
    if (!deletionResponse.ok) return respond("ACCOUNT_DELETION_FAILED", 503);
    return new Response(JSON.stringify({ deleted: true }), { status: 200, headers: HEADERS });
  } catch (error) {
    console.error("delete-account request failed", error instanceof Error ? error.name : "unknown");
    return respond("ACCOUNT_DELETION_FAILED", 503);
  }
});
