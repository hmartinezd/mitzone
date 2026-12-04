# Real-device beta acceptance — still outstanding

Use only an owner-selected nonproduction Supabase project, dedicated adult test
accounts and consenting testers. Do not use simulated coordinates as evidence
of physical overlap. Do not log credentials, exact coordinates, report details,
tokens or private message bodies. A SQL fixture pass does not satisfy this sheet.

Prerequisites: approved staging migration/function parity, same-install
registration email confirmation and recovery configuration, owner-controlled
signing, at least two physical Android phones, and a named report reviewer.
No staging deployment or distribution is authorized merely by this checklist.

| Step | Pass criterion |
|---|---|
| Register A/B | Both can sign up, receive confirmation, return to the intended app/login, create separate minimum profiles; existing email/password rules stay enforced |
| Recover A | `mitzone://auth/reset-password` returns on the same installation, validates recovery session, accepts a changed password and restores ordinary sign-in; expired links fail safely |
| Profile boundary | A can edit A; B sees only permitted public fields after eligible context; another account cannot read/write private A fields |
| Permission vs consent | Discovery permission alone never records presence; cancelling consent creates no evidence; each account has its own consent |
| Voluntary overlap | A/B physically share coarse context, explicitly activate and keep Home foreground/visible long enough for at least5min genuine overlap; background/hidden views stop observations |
| Encounter | A/B see one stable shared-context encounter per session segment; no exact pin, raw cell identifier or duplicate card/count after refresh |
| Mutual connection | A sends once; B sees the request on entering/reselecting Matches; only B can accept; no chat before acceptance; seven-day cutoff is enforced |
| Chat | Both send and receive without reopening; failures preserve drafts/retry identity; duplicate taps do not duplicate messages |
| Stop | Stop removes active evidence; pending/failure remains truthful; no refresh revives the stopped UUID; a new session requires explicit activation |
| Block | B blocks A; both lose request/profile/chat/history access as applicable; direct stale links and sends fail; unblock does not restore old consent/history |
| Report | A can submit an appropriate report once; failed submission is not shown as success; authorized reviewer can actually triage it; ordinary users cannot read reports |
| Device failures | Denied permission, disabled services, stale GPS, lost connectivity, background/foreground, account switch and restart remain recoverable and truthful |
| Release review | Actual candidate version/backend, permissions, policy/contact/age/retention/deletion disclosures and reviewer ownership are recorded before invitations |

Registration confirmation currently depends on the selected Supabase Site URL/
email template because signup does not pass emailRedirectTo. Recovery allowlist
verification alone is insufficient. Current runtime configuration/signing and
physical devices have not been supplied/selected by this local test batch.

## Dev two-emulator validation — 2026-11-28

The Android debug build from `7ee4daf` ran on `emulator-5554` and
`emulator-5556` with separate approved accounts in Dev
(`bqlerixwfusmfesfhupz`). The devices shared a simulated Tampa location. This
validates the hosted app-to-backend flow with a location fixture. Physical
co-presence and real-device acceptance remain open.

- Both users explicitly activated foreground presence. Dev showed at least four
  successful refreshes per account and 301 seconds of continuous overlap in
  compatible coarse contexts. The same encounter was visible to both accounts.
- Account A sent a request through **Say Hi**. Account B accepted through
  **Accept**. Dev showed the accepted request and the same connection to both
  accounts. Each received a test message in the already-open conversation.
- Before the successful run, Android put `5554` to sleep at its 60-second screen
  timeout. The app paused foreground refresh, and Dev recorded only 64 seconds
  of overlap. A longer emulator screen timeout kept the Home screen visible on
  the successful run.
- A Flutter regression reproduced a separate **Resume presence** failure
  after a process restart. The app restored the displayed expiry, but the
  refresh service and repository had lost the lease held in memory. The local
  fix looks up the current account's matching unexpired lease only after an
  explicit **Resume presence** tap, rechecks foreground authorization, and
  refreshes the existing lease with its original expiry. The new tests cover
  explicit resume, rescheduling, cancellation on loss of foreground
  authorization, and a missing or expired lease. Flutter analysis, 73 focused
  tests, and the Android debug build passed.

### Follow-up Dev safety checks — 2026-12-02

- The corrected Android debug APK was installed on `5554` and its installed
  fingerprint matched the local Dev build. The app is ready on Home. The
  on-device restart test awaits a fresh, manually activated lease. The
  previous leases expired. Once activated, restart while the lease is valid,
  leave **Resume presence** untouched for at least 100 seconds, then manually
  tap it. Confirm that Dev retains the original lease and expiry, starts a new
  observation segment after the inactive gap, and advances it at the next
  foreground refresh. Only the automated restart regression has passed so far.
- The earlier two-emulator run confirmed **Stop** through the normal UI and
  authenticated reads showed no remaining presence record for either account.
  Recheck Stop after the corrected build's live Resume test.
- B blocked the verified test peer A through the app. Dev then showed neither
  account the encounter, request or connection. Both accounts were denied
  access through the old conversation's read RPC and direct message reads.
  Neither could read the other's private profile, presence evidence, or
  blocked public profile. The test pair remains blocked.
- Both ordinary test accounts received HTTP 403 when reading reports. The
  labeled **Other** test submission did not produce a visible receipt or a
  matching POST in the checked Dev logs. Submission and moderator triage are
  unverified. Retest with an eligible test pair and a named reviewer before
  opening the beta to friends and family.

At `ceb3967`, Flutter analysis, 109 focused app tests and five preflight
tests passed locally. See [the distribution checklist](beta-distribution.md)
for release configuration and isolation gates.
