import assert from "node:assert/strict";
import test from "node:test";
import { dispatchReportAlerts } from "./handler.ts";

const config = {
  secret: "a".repeat(48),
  supabaseUrl: "https://db.example.test",
  serviceKey: "dummy-backend-key",
  resendKey: "dummy-email-key",
  from: "alerts@example.test",
  recipient: "moderator@example.test",
};
const report_id = "00000000-0000-0000-0000-000000000111";
const lease_token = "00000000-0000-0000-0000-000000000222";
const trigger = (secret = config.secret) =>
  new Request("https://function.example.test", {
    method: "POST",
    headers: { "x-report-alert-secret": secret },
    body: JSON.stringify({ recipient: "wrong@example.test", text: "PRIVATE TEST MARKER" }),
  });

function stub({ providerStatus = 200, queued = true, ack = true } = {}) {
  const calls: Array<{ url: string; body: string; headers: Headers }> = [];
  const request: typeof fetch = async (input, init) => {
    const url = String(input);
    calls.push({ url, body: String(init?.body), headers: new Headers(init?.headers) });
    if (url.endsWith("/claim_mitzone_report_alerts")) {
      return Response.json(queued ? [{ report_id, lease_token, details: "PRIVATE DB MARKER" }] : []);
    }
    if (url === "https://api.resend.com/emails") return Response.json({}, { status: providerStatus });
    if (url.endsWith("/finish_mitzone_report_alert")) return Response.json(ack);
    throw new Error("Unexpected destination");
  };
  return { request, calls };
}

test("wrong scheduler credential and missing provider setup cannot claim or send", async () => {
  const { request, calls } = stub();
  assert.equal((await dispatchReportAlerts(trigger("wrong"), config, request)).status, 401);
  assert.equal((await dispatchReportAlerts(trigger(), { ...config, resendKey: "" }, request)).status, 503);
  assert.equal(calls.length, 0);
});

test("generic email uses only configured recipient; success acknowledges the correct lease", async () => {
  const { request, calls } = stub();
  const result = await dispatchReportAlerts(trigger(), config, request);
  assert.deepEqual(await result.json(), { claimed: 1, sent: 1 });
  assert.equal(calls.length, 3);
  const mail = calls[1];
  assert.equal(mail.url, "https://api.resend.com/emails");
  assert.deepEqual(JSON.parse(mail.body).to, [config.recipient]);
  assert.doesNotMatch(mail.body, /PRIVATE|wrong@example|00000000/);
  assert.match(mail.headers.get("Idempotency-Key") ?? "", /^mitzone-report-alert\/[a-f0-9]{64}$/);
  assert.deepEqual(JSON.parse(calls[2].body), { p_report_id: report_id, p_lease_token: lease_token });
});

test("provider failure leaves the alert pending and retries use the same key", async () => {
  const fail = stub({ providerStatus: 503 });
  const retry = stub();
  assert.equal((await dispatchReportAlerts(trigger(), config, fail.request)).status, 503);
  assert.equal(fail.calls.length, 2);
  assert.equal((await dispatchReportAlerts(trigger(), config, retry.request)).status, 200);
  assert.equal(fail.calls[1].headers.get("Idempotency-Key"), retry.calls[1].headers.get("Idempotency-Key"));
});

test("empty queue sends nothing; rejected acknowledgement is surfaced", async () => {
  const empty = stub({ queued: false });
  assert.deepEqual(await (await dispatchReportAlerts(trigger(), config, empty.request)).json(), { claimed: 0, sent: 0 });
  assert.equal(empty.calls.length, 1);
  const stale = stub({ ack: false });
  assert.equal((await dispatchReportAlerts(trigger(), config, stale.request)).status, 503);
});
