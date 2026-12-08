# Private beta distribution — current blockers and next actions

## Android Closed Testing — 2026-12-06

| Item | Decision |
| --- | --- |
| Play track | Closed Testing |
| Track name | Mitzone Friends & Family |
| Initial cohort | 10–20 invited testers |
| Backend | Mitzone Staging (`https://arnikuoruzadqydhqfoj.supabase.co`) |
| Feedback | Private WhatsApp group |
| Candidate | Android 0.1.0 (version code 1, pending Play Console confirmation) |
| Application ID | `com.venkoi.mitzone` |
| Tester access | Google Groups, `mitzone-beta-testers@googlegroups.com` |
| Play status | Owner reported the signed AAB uploaded and under review on 2026-12-07 |

Play membership controls installation. Staging confirmation and password
recovery still require a working email path for non-team addresses. The last
verified Staging configuration used Supabase's team-only default mailer. If
that remains current, the smallest correction is to configure an approved SMTP
sender on Staging and verify real confirmation and recovery emails on Android
before inviting testers. This can be done using the submitted candidate.
See [Staging Auth evidence](beta-staging-auth-urls.md) and
[Supabase Auth email restrictions](https://supabase.com/docs/guides/auth/auth-smtp).

Use the [signed release candidate](../build/app/outputs/bundle/release/app-release.aab).
The completed local verification matched the owner-controlled signing certificate,
read the package and version from the manifest, found the expected Staging endpoint
and public client key, and found no known privileged credential patterns.
Certificate SHA-256:
`83:3F:FE:B5:72:EE:6B:A7:2E:E3:8B:8E:60:C5:96:8A:93:17:C8:69:39:00:12:8D:76:F4:00:05:21:09:FF:13`.
AAB SHA-256:
`928c67ba586d7ebc3a2fbd8b08aa7b17391b1e82168f8144374cd8a3e346c9c4`.

### Play Console

1. Select the Mitzone app in the authorized developer account. Confirm permissions
   to release to testing tracks. If there is no app record, use **All apps →
   Create app** with owner-approved listing details. Complete applicable Dashboard
   tasks, including store listing, App content declarations, Data safety,
   privacy policy, and app access instructions for review.
2. Open **Test and release → App bundle explorer** and check existing artifacts and
   releases for version code 1. Verify the registered upload certificate under
   **Test and release → Setup → App signing** (also accessible through **App
   integrity**). For a first release follow the Play App Signing setup prompt when
   authorized. Reuse the existing owner-controlled upload key. Play signs the
   distributed APKs with the app signing key.
3. After authorization, open **Test and release → Testing → Closed testing →
   Create track**, enter **Mitzone Friends & Family**, then **Create track**.
   Under **Countries / regions**, select the countries where the invited testers
   use Google Play. Under **Testers → Google Groups**, add
   `mitzone-beta-testers@googlegroups.com` and save changes. Verify group
   membership uses the same Google accounts that will opt in on Play.
   Set a feedback URL or email in Play Console. Share private WhatsApp access
   directly with the invited cohort if the owner prefers to keep the join link
   out of the Play opt-in page.
4. With separate upload approval, open **Manage track → Releases → Create new
   release**, add the existing AAB, verify Play resolves `com.venkoi.mitzone`
   and `0.1.0 (1)`, add release notes, then **Next**. Resolve validation errors.
   If code 1 was already consumed by another artifact, stop for a version decision.
5. With separate publication approval, confirm the Closed Testing track and use
   the release review/rollout control. In **Publishing overview** send changes
   for review when prompted, and publish approved changes if managed publishing
   holds them. Once the test is available, copy the opt-in link from **Testers**
   and share it privately. Each tester opts in and installs with the same Google
   account on the allowlist. Confirm a pilot install from Play before inviting
   the rest of the cohort.

The 12-testers-for-14-continuous-days rule applies when seeking production
access from a qualifying personal account created after November 13, 2023.
Check account eligibility in Play Console and aim for 12–20 opted-in testers
if the rule applies. See [Closed Testing setup](https://support.google.com/googleplay/android-developer/answer/9845334),
[release and rollout](https://support.google.com/googleplay/android-developer/answer/9859348),
[Play App Signing](https://support.google.com/googleplay/android-developer/answer/9842756)
and [personal account requirements](https://support.google.com/googleplay/android-developer/answer/14151465).

### Local candidate results

- The app and its resolved Dart packages contain no Cupertino icon font
  references. The bundle includes Material Icons. No app dependency change or
  rebuild was necessary for the Flutter warning.
- The universal APK derived from the existing bundle matched the owner
  certificate. A clean install and cold launch succeeded on the Android
  emulator. Android resolved both `mitzone://auth/callback` and
  `mitzone://auth/reset-password` to Mitzone. Fine and coarse location
  permissions were denied and the OS reported both location AppOps as ignored
  on clean launch. These checks cover Android routing and the initial permission
  state. The signed-in restart, actual email, and server-side checks below
  remain pending.
- On 2026-12-07, the signed candidate showed **Activate presence** on the
  Android API 37 emulator. With coarse and fine location allowed in the
  foreground, three AppOps samples over 130 seconds showed no new coarse or
  fine location access. This covers idle presence with permission granted.
  Recovery of an active presence lease after restart and Stop still need
  device and Staging evidence.
- A signed-in cold restart on the emulator restored the account and showed
  **Activate presence**. Android AppOps recorded a new fine-location access
  before any presence action. Home automatically loads nearby events through
  the discovery location provider, which shares the foreground location
  adapter with presence. AppOps cannot attribute access to a specific
  provider or prove a presence write. The broader no-location-on-restart
  check failed, while active-lease recovery, presence consent and Stop
  remain open. If zero automatic location access is required, gate the
  discovery location read behind an explicit discovery action and retest
  before distribution. No implementation change was made.
- 54 focused Flutter tests passed for password recovery, explicit presence
  Resume after restart, no automatic presence refresh, Stop, and blocking.
  These local tests used test doubles for runtime and backend dependencies.
- The previous debug installation was preserved in emulator snapshot
  `mitzone-before-staging-20261206`.

### 0.1.1 physical Android acceptance

Use the local signed [Staging APK](../.artifacts/release-candidate/mitzone-staging-0.1.1-2.apk)
with version name 0.1.1 and code 2. Use a clean phone for first launch.
Check for an installed package before installing. If the package is already
installed from Play, verify signing compatibility before changing the
installation. Use a clean device if the certs differ, or obtain the owner's
approval before removing a local installation and its data.

On a fresh install, open Mitzone from the launcher. Check the icon, both
splash screens, all three onboarding pages and sign-in/registration.
After sign-in, check navigation and the accepted in-app icons. For the
live Auth check, use an approved Staging mailbox and open the real links
on the same phone. Keep the installation and its data in place between
starting recovery and opening the link.

Record two types of location evidence independently. Android's privacy
dashboard and AppOps show device location access for the package. Home can
request a location for Discovery at startup with granted permission. This
is a separate path from explicit presence and the OS entry does not establish
a presence write. If acceptance requires zero automatic location access,
the previously observed Discovery startup behavior remains a failing check.

For Active Presence, have an authorized Staging reviewer check only the
controlled account's geolocation rows in `presence_evidence` with
`consent_scope = 'foreground-explicit'`. Compare row identity,
`observed_end` and `expires_at` before and after each step. Do not record
identifiers or location in shared notes.

1. Start a real on-device session with explicit consent. Leave the foreground
   lease unexpired, force-stop and reopen the app. Before touching Resume,
   watch for at least two 60-second refresh intervals. Pass if no new presence
   row appears and the previous observation does not advance.
2. Tap Resume. Pass if it refreshes the existing eligible lease without
   extending its original expiry. If no matching lease exists, verify that
   the UI requires Stop and fresh explicit activation.
3. Tap Stop and verify that the active evidence is removed. Wait again, then
   reopen the app and verify no presence row reappears or advances. Log any
   separate Discovery location access independently.

The signed AAB for the Play update is a later deliverable. Code 2 still
requires Play Console availability confirmation.

### 0.1.1 Staging validation status — 2026-12-07

- The signed 0.1.1 (2) APK installed and cold-launched on the emulator. Its
  original debug installation was preserved in snapshot
  `mitzone-before-rc-staging-20261207`.
- A read-only check of the current Staging Auth settings confirmed email
  authentication and registration are enabled and email auto-confirmation
  is disabled. The owner reported successful Android email confirmation and
  password reset. Device and build attribution are pending because the
  observed local emulator still showed onboarding. Verify delivery to a
  non-team mailbox separately if the tested mailbox was a team address.
- Foreground consent and lease checks still require physical-device
  evidence. The observed Home Discovery read is recorded separately from
  presence writes. Blocking, report submission and reviewer confirmation
  require the controlled pair and designated reviewer.

### Personalized Home, Staging candidate — 2026-12-08

The [signed Staging APK with profile media](../.artifacts/release-candidate/mitzone-staging-0.1.1-2-profile-media.apk)
is version 0.1.1 (2). The previously signed APK and submitted AAB were
preserved. Staging alone received migration `0033_private_profile_media.sql`.
Images are kept in private database rows, with owner-scoped cover access,
existing public-profile eligibility for peer avatars, and account-deletion
cascade. The database accepts only bounded, pixel-only PNG payloads.

The signed Staging APK showed the approved Home header and Presence controls
directly beneath it. A test cover uploaded, saved a non-default position,
and reloaded after a cold restart. It also loaded on emulator-5558 after
a separate sign-in to the same account. Removing the test image restored
the default. The rollback-only backend checks exercised
metadata rejection, cover ownership and removal, avatar visibility before
and after a block, account deletion, and report submission and reviewer
access. These checks used synthetic fixtures and left no test accounts or
reports behind.

The signed-in account on emulator-5556 matches the single enrolled Staging
reviewer. The owner confirmed that the private review portal opened using
that account. Staging currently has zero active connections and zero recent
unblocked encounters, so live block/report acceptance needs a legitimate
eligible pair. A deliberate activation interrupted the first emulator idle
observation. The app confirmed Stop. The first server read still showed one
row, and a subsequent read showed zero. A separate cold restart started with
zero explicit rows and still showed zero after 130 seconds. Active-lease
restart, explicit Resume and Stop timing on a real phone remain open. Play Console availability for code 2 has not
been confirmed.

### Hector’s remote Play acceptance checklist

Once the approved 0.1.1 pilot is available in **Mitzone Friends & Family**,
update from Google Play using the opted-in account. Keep your existing app
data. Record the phone model, Android version and the version shown by Play.

- Check the launcher icon, then force-stop and reopen Mitzone to see both
  splash screens. Confirm your existing account and onboarding completion
  survive the update. The three onboarding pages are a separate clean-install
  check already exercised on the emulator.
- Check navigation and icons on Home, Explore, Nearby, Chat and Profile.
  Note the screen and action for any visual defect.
- With approved Staging test accounts, complete the real registration link
  and password-reset link on this phone. Confirm both return to the expected
  screen and that the new password signs in.
- With a reviewer ready, explicitly activate presence at a real location.
  Restart during the unexpired session and wait two minutes before tapping
  Resume. Ask the reviewer to confirm the presence row did not change.
  Tap Resume to refresh the same lease, then Stop and verify that the
  active row disappears and stays absent after reopening. Log Discovery
  location access separately from any change to the presence record.
- With a second controlled account, file one labeled test report while its
  profile is reachable. Have the reviewer confirm receipt and that ordinary
  users cannot read it. Then block the account and verify access disappears
  for both users, including from an already-open conversation.

Send only pass/fail, redacted screenshots and the time of any failure. Keep
email links, test credentials, report contents and location details private.

### Pre-invite physical Android validation

Use a clean, USB-authorized physical Android device. Confirm the serial with
`adb devices -l` and check for an existing installation with
`adb -s SERIAL shell pm path com.venkoi.mitzone`. Preserve any existing app
data and stop on a signing mismatch. Use Android
[bundletool](https://developer.android.com/tools/bundletool) to derive an APK
set from the preserved AAB. Supply the existing keystore and alias explicitly
and enter passwords at local prompts or through protected temporary password
files. Install the matching APK set with `bundletool install-apks --apks=PATH
--device-id=SERIAL`. For a universal APK, extract `universal.apk` and use
`adb -s SERIAL install PATH` on the clean phone. Verify the installed version
and use only approved Staging accounts. Repeat Play-delivered install validation
after the track is authorized and available.

| Check | Procedure and pass criteria |
| --- | --- |
| Email confirmation | Register an eligible controlled Staging address, open the real email on the same Android installation, and confirm that the configured callback opens Mitzone and allows sign-in. Record mail delivery and the observed route without recording the link. Verify a non-team address can receive mail before inviting external testers. |
| Password recovery | Request recovery on the same installation, open the real email and confirm only a valid recovery link opens password reset. Set a new password, verify sign-in, and check expired/replayed links cannot reset the password. Preserve app data throughout so the PKCE verifier survives. |
| No automatic presence location | Grant while-in-use permission during an explicit test, then restart during an active lease. Stay on the presence screen without tapping Resume. Check the Android privacy dashboard and reviewer-visible coarse Staging evidence across at least two expected refresh intervals. Expect zero new presence writes or refreshes. Android AppOps can also reflect Discovery, so compare authorized Staging evidence to attribute presence behavior. |
| Explicit Resume | Tap Resume and verify only an eligible foreground session refreshes. If process death discarded the in-memory lease, verify the app directs the tester to Stop and explicitly activate again, without silently starting a new lease. Check background and expiry behavior on a real phone. |
| Stop | Tap Stop during active presence, verify confirmation and removal of the active server record, and observe no new refreshes after navigating away, returning, or restarting. Check an existing accepted chat remains usable. |
| Block | Use two approved accounts with a real connection. Block B from A, then verify relationship/chat access fails for both, including stale actions. Unblocking must not restore the old relationship or chat. |
| Report and review | From an eligible UI surface, file a clearly labeled test report against the controlled test account. Verify exactly one matching row with the designated authorized Staging reviewer and confirm ordinary accounts cannot read reports. Keep report contents and identifiers out of screenshots and WhatsApp. |

Record build, device/Android version, time, test result and redacted evidence.
A single emulator can exercise launch and some app UI behavior. Physical
presence requires real location and consent, and the block/report flow still
requires two controlled accounts and an authorized reviewer. Keep the existing
account deletion, support/privacy, accessibility and Staging security checks
open until independently verified.

## Historical friends-and-family checklist — 2026-12-02

The canonical checkout matched GitHub `main` at `ceb3967`. The core journey
passed on Dev with two Android emulators, including mutual connection and
messages in both directions. That evidence is recorded in
[the two-device smoke test](beta-two-device-smoke.md).

### Release blockers

- **Isolated backend and onboarding.** Designate an owner-approved beta Supabase
  project. The existing Staging project has historical schema and Auth URL
  verification, but still needs current function, RLS and Auth verification
  with the beta candidate. The canonical checkout has a template, but no
  `config/beta.json`. Compile only the approved beta URL and its public
  publishable key into the release. Provider keys, SMTP credentials, and
  Supabase privileged keys stay on the backend. Check the compiled artifact
  for the expected beta endpoint before distributing it.
- **Access for external testers.** Invite email addresses through the store
  testing track. Testers then create separate app accounts through email and
  password. The store invite and Supabase account are independent. The last
  documented Staging setup had email confirmation enabled and custom SMTP
  disabled. Supabase's built-in mailer does not send to non-team addresses.
  Use an approved mail sender or owner-provisioned beta accounts with a verified
  recovery path. Verify one non-team signup, email confirmation and password
  reset with the signed candidate. If signups are meant to be invite-only at the
  backend, confirm that policy separately. A store invite alone does not
  restrict the public Auth endpoint.
- **Android.** The debug APK uses `com.venkoi.mitzone` and targets API 36.
  Supply the owner-controlled upload key through ignored
  `android/key.properties`. The release task rejects debug-signing fallback.
  Confirm Play Console access, the app record and next unused version code,
  build an isolated signed AAB, and smoke-test it on a physical Android phone.
  Internal Testing supports up to 100 invited testers. The 12-tester closed
  test requirement for applicable new personal accounts is a production gate.
- **iOS only.** TestFlight requires an authorized Apple team, provisioning
  and App Store Connect app record. This Mac has macOS 14.8.9, Xcode 16.2
  and the iOS 18.2 SDK. Use a compatible build host with Xcode 26 and the iOS
  26 SDK or later, sign and smoke-test on a physical iPhone, then submit the
  first build for external TestFlight review. Android can go first.
- **Safety and support.** Finish the live Resume, Stop, block and report checks
  on the selected beta candidate. Verify its account-deletion path, and give
  testers a named support contact and clear privacy, eligibility and retention
  information. Assign someone to review reports before invitations go out.

### Important but not blocking

- Use a monitored email address in the Android invitation and TestFlight's
  built-in feedback on iOS. The app has a user safety reporting flow and
  in-app status messages. No dedicated product-feedback submission was found.
- Firebase Analytics and Crashlytics hooks exist. The event names are limited,
  but the local Firebase platform files are absent and collection was not
  verified. Treat telemetry as unavailable until an isolated beta Firebase
  configuration and a privacy-safe test event or crash are verified. The
  first cohort can use the monitored feedback channel.

### Post-beta improvements

- Add in-app product feedback or richer analytics only if the initial cohort
  needs them. Push delivery can remain deferred.

**Next:** Approve the isolated project that will serve the Android beta, then
use one non-team email to verify its signup, confirmation and recovery before
any tester invitations.

References: [Play internal testing](https://support.google.com/googleplay/android-developer/answer/9845334),
[Play target SDK policy](https://support.google.com/googleplay/android-developer/answer/11926878),
[TestFlight external testing](https://developer.apple.com/help/app-store-connect/test-a-beta-version/invite-external-testers),
[Apple upload requirements](https://developer.apple.com/support/upcoming-requirements/),
and [Supabase Auth mail](https://supabase.com/docs/guides/auth/auth-smtp).

## Historical distribution review — 2026-11-04

This review was preparation and local inspection. No new paid service was
required by that plan.

## Android: shortest practical validation path

- The coordinator recorded a successful local Android debug compile. A debug APK built without runtime defines is compile evidence only: normal startup fails closed without valid backend configuration.
- `adb devices -l` currently lists no attached device. Connect an authorized Android test phone first; use two consenting accounts/devices for the shared-presence → encounter → mutual connection → bidirectional chat → block/report exercise. Simulated location is not real presence evidence.
- Select an owner-authorized nonproduction backend and an ignored local configuration based on `config/beta.example.json`: `APP_ENV=staging`, HTTPS `SUPABASE_URL`, and a client publishable/anon key only. Passing preflight validates configuration shape, not backend ownership, deployed migrations, grants or service health. Do not automatically reuse development/production configuration.
- `android/key.properties` is absent in both the beta worktree and original checkout. The new release guard deliberately refuses debug-key fallback. The owner must select an existing owner-controlled signing key, or separately approve key creation, and supply local signing metadata securely. Never print or commit key files/passwords. Keep the existing application ID `com.venkoi.mitzone` and verify signing compatibility with any installed copy before attempting an update.
- Once staging and signing are explicitly selected, build a local candidate and exercise registration, confirmation, profile persistence, recovery, presence/Stop/expiry, connections, chat and safety controls on actual devices. Uploads or sharing a build with testers require separate owner approval. Optional push must remain honestly unavailable until its configuration/delivery is verified; it is not a substitute for in-app refresh.

## Email confirmation and recovery are separate gates

The native Android manifest handles the `mitzone` scheme and `auth` host. Recovery explicitly requests `mitzone://auth/reset-password`; the selected staging Supabase project must allow that exact redirect and retain the verified recovery template/PKCE flow. Follow `docs/password-recovery.md` for warm/cold, expiry/replay and new-password-login checks.

`SupabaseAuthRepository.signUp()` currently passes **no `emailRedirectTo`**. Registration confirmation therefore follows the selected Supabase project's Site URL and email-template settings. Recovery allowlisting does not prove registration returns to the app. Inspect the intended staging Site URL/template and test the actual confirmation email on the same installation; record whether the app callback or browser-confirm-then-sign-in flow works. Do not silently change shared server settings, invent an unapproved redirect, disable confirmation or weaken auth to make the test pass.

## iOS: distinguish local compilation from TestFlight eligibility

Local inspection found macOS **14.8.9**, selected `/Applications/Xcode.app` **16.2**, and Apple Swift **6.0.3**. No alternative Xcode was found in `/Applications`, the user's Applications directory or Spotlight results, and no standard system/user `.xctoolchain` installation was found. No applications or OS settings were updated.

1. **Current dependency compilation blocker:** the resolved Firebase iOS SDK is **12.19.0**. Its package requires Swift tools **6.1**, while the installed compiler is 6.0.3. Generated Flutter SPM package metadata has been repaired; it does not resolve this compiler mismatch. Do not downgrade dependencies or alter package contracts merely to hide the host problem.
2. **Current TestFlight/upload requirement:** since April 28, 2026, iOS builds uploaded to App Store Connect must be built with **Xcode 26 or later using iOS 26 SDK or later**. Apple's upload documentation explicitly applies this build requirement to TestFlight as well as customer distribution. Xcode 16.3 might address the local Swift 6.1 minimum, but is insufficient for current TestFlight submission. [Apple SDK minimum requirements](https://developer.apple.com/news/upcoming-requirements/?id=04282026a), [Apple upload-build requirements](https://developer.apple.com/help/app-store-connect/manage-builds/upload-builds).
3. **Host prerequisite:** Apple's requirements list Xcode 26 on macOS **15.6 or later**; even Xcode 16.3 requires macOS 15.2. The current macOS 14.8.9 host therefore needs an owner-approved OS/Xcode upgrade or an already available compatible Mac. Xcode 26 supports an iOS 15 deployment target, so using its SDK need not raise this app's existing iOS 15 minimum. [Apple Xcode system requirements](https://developer.apple.com/xcode/system-requirements/).

No Apple development team is configured in the checked-in Xcode project. After obtaining a compatible build host, the owner must select an authorized existing Apple team/provisioning setup, validate the candidate on a physical device, and explicitly approve any App Store Connect/TestFlight upload. This review does not assume account availability or authorize purchases.

## Evidence required before inviting users

Record the chosen staging project, candidate version/build and signing identity without credential values; migrated security-test/staging parity evidence; two-account real-device results; actual auth email delivery/callback behavior; report-review and feedback ownership; finalized privacy/contact/age/retention disclosures; and a rollback/support plan. Local compile/tests, existing documentation and configuration shape are not substitutes for these observed results. See `docs/beta-readiness.md` for the coordinator's final combined gate status.
