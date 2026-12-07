# Mitzone report review and optional alerts

A report submitted from **Report user → Safety concern → Submit report** is
stored privately. The new database migration creates one durable alert record
in the same transaction. Ordinary app accounts cannot browse reports. An
enrolled reviewer uses a dedicated verified account and the limited review RPC;
email contains no report ID, details, profile data, or attachments. No app
update is required for the existing Report user flow.

## Where to review

- **Closed Alpha / Beta:** [Private report review](https://venkoi.com/mitzone/reports).
  Sign in with an existing Mitzone Beta reviewer account. The portal is tied to
  Beta (Mitzone Staging) and does not accept DEV sessions.
- **DEV:** use the original Mitzone DEV project (`bqlerixwfusmfesfhupz`, as used by
  `config/dev.json`) and the local review helper below. Run it only with an
  authorized DEV reviewer account. Do not copy Beta sessions, access grants,
  or alert credentials into DEV.
- The website's per-case escalation action opens an official channel only
  after manual confirmation. It does not transmit case data, file a report,
  or record that an external report was sent. Do not contact authorities in
  drills.

## Owner configuration (email remains optional and off by default)

1. Verify the target Supabase environment before applying 0032 and identify the reviewer's dedicated, confirmed Auth account by its UUID. Enroll
   that single approved identity in `mitzone_moderation.reviewers` through the
   database admin. Never grant database admin or use reviewer email claims as
   authorization. To revoke access, delete that single enrollment row.
2. If email alerts are explicitly enabled, deploy `dispatch-report-alerts` with an independent random scheduler secret
   (at least 32 characters), a Resend sending key limited to a verified sending
   domain, a verified From address, and the authorized recipient. The runtime
   service role stays on Supabase and is not given to the reviewer. Configure
   `MITZONE_REPORT_ALERT_SECRET`, `MITZONE_REPORT_RESEND_KEY`,
   `MITZONE_REPORT_ALERT_FROM`, and `MITZONE_REPORT_ALERT_TO` as secrets.
3. Configure a private scheduler to POST to the deployed function at least once
   per minute with `x-report-alert-secret` from protected secret storage (for
   example, Supabase Vault with Cron). Do not create a webhook on raw reports or
   send reports to any third-party service. Monitor repeated HTTP 503s and alert
   rows with no sent timestamp after 12 attempts or 23 hours from the first
   attempt. Jobs are retried after lease expiry only within that 23-hour window,
   safely inside the provider’s 24-hour idempotency retention window.
   Investigate provider status before manually replaying an old failed alert.
4. For DEV or as a terminal fallback, the reviewer runs `python3 tool/review_reports.py https://<project-ref>.supabase.co`
   in a trusted terminal with their own staff login. Credentials are prompted and
   not saved. Never paste report details in Slack, email, shell transcripts, or
   shared screen captures. Pass the last row's timestamp and ID as the two cursor
   arguments for older pages. This pilot review tool does not replace the need
   for a named reviewer, a monitoring schedule, and a documented escalation plan.

## DEV drill (email checks only after explicit sender/recipient approval)

Use only two synthetic DEV accounts. From A, report B as **Safety concern**
with a unique marker such as `MITZONE-QA-<timestamp>` and no sensitive content.
Verify the reviewer can find exactly that marker in the DEV queue. If email
alerts were separately authorized and enabled, verify one generic alert. Verify an ordinary account cannot open the queue. Do not
contact real authorities or include material in the drill. Check what to do in
a real case with the named reviewer before certifying the Play declaration.
