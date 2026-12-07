import { dispatchReportAlerts } from "./handler.ts";

Deno.serve((req) => dispatchReportAlerts(req, {
  secret: Deno.env.get("MITZONE_REPORT_ALERT_SECRET"),
  supabaseUrl: Deno.env.get("SUPABASE_URL"),
  serviceKey: Deno.env.get("SUPABASE_SERVICE_ROLE_KEY"),
  resendKey: Deno.env.get("MITZONE_REPORT_RESEND_KEY"),
  from: Deno.env.get("MITZONE_REPORT_ALERT_FROM"),
  recipient: Deno.env.get("MITZONE_REPORT_ALERT_TO"),
}));
