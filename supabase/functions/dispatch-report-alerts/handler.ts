const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

export interface ReportAlertConfig {
  secret?: string;
  supabaseUrl?: string;
  serviceKey?: string;
  resendKey?: string;
  from?: string;
  recipient?: string;
}

function response(status: number, data: Record<string, unknown>) {
  return Response.json(data, { status, headers: { "Cache-Control": "no-store" } });
}

async function sameSecret(given: string, expected: string) {
  const text = new TextEncoder();
  const digest = (x: string) => crypto.subtle.digest("SHA-256", text.encode(x));
  const [left, right] = await Promise.all([digest(given), digest(expected)]);
  const a = new Uint8Array(left);
  const b = new Uint8Array(right);
  let diff = 0;
  for (let i = 0; i < a.length; i++) diff |= a[i] ^ b[i];
  return diff === 0;
}

// There is no request-controlled recipient, subject, body, or report lookup.
// The scheduler's credential is independent of the privileged backend key.
export async function dispatchReportAlerts(
  req: Request,
  config: ReportAlertConfig,
  request: typeof fetch = fetch,
): Promise<Response> {
  if (req.method !== "POST") return response(405, { error: "method" });
  const { secret, supabaseUrl, serviceKey, resendKey, from, recipient } = config;
  if (!secret || secret.length < 32 ||
    !await sameSecret(req.headers.get("x-report-alert-secret") ?? "", secret)) {
    return response(401, { error: "unauthorized" });
  }
  if (!supabaseUrl || !serviceKey || !resendKey || !from || !recipient) {
    return response(503, { error: "not_configured" });
  }
  const rpc = (name: string, args: object) =>
    request(new URL("/rest/v1/rpc/" + name, supabaseUrl), {
      method: "POST",
      headers: { apikey: serviceKey, Authorization: "Bearer " + serviceKey, "Content-Type": "application/json" },
      body: JSON.stringify(args),
      signal: AbortSignal.timeout(8000),
    });
  let claims: Array<{ report_id: string; lease_token: string }>;
  try {
    const res = await rpc("claim_mitzone_report_alerts", { p_limit: 5 });
    if (!res.ok) return response(503, { error: "claim" });
    claims = await res.json();
    if (!Array.isArray(claims)) return response(503, { error: "claim" });
  } catch {
    return response(503, { error: "claim" });
  }
  let sent = 0;
  for (const claim of claims) {
    if (!claim || !UUID.test(claim.report_id) || !UUID.test(claim.lease_token)) continue;
    try {
      // Stable across retries without exposing the internal report identifier to mail.
      const digest = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(claim.report_id));
      const deliveryKey = Array.from(new Uint8Array(digest), b => b.toString(16).padStart(2, "0")).join("");
      const delivered = await request("https://api.resend.com/emails", {
        method: "POST",
        headers: {
          Authorization: "Bearer " + resendKey,
          "Content-Type": "application/json",
          "Idempotency-Key": "mitzone-report-alert/" + deliveryKey,
        },
        body: JSON.stringify({
          from,
          to: [recipient],
          subject: "Mitzone: new report",
          text: "A new report is waiting in the private Mitzone review queue. Sign in to the authorized review tool to review it. Please do not reply with report details.",
        }),
        signal: AbortSignal.timeout(8000),
      });
      if (!delivered.ok) continue;
      const finished = await rpc("finish_mitzone_report_alert", {
        p_report_id: claim.report_id,
        p_lease_token: claim.lease_token,
      });
      if (finished.ok && await finished.json() === true) sent++;
    } catch {
      // Lease expiry permits retry. No report contents or provider bodies logged.
    }
  }
  return response(sent === claims.length ? 200 : 503, { claimed: claims.length, sent });
}
