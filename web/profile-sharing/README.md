# Mitzone profile sharing on venkoi.com

This package targets `hmartinezd/venkoi`, the existing Vercel website checkout.
Apply `integration/venkoi.patch` to that repository and merge `public/` into
its public directory. The patch preserves the private reviewer portal's route
and authorization. It adds a profile-only rewrite and the locale exceptions
needed for the fallback and association files.

Verify each enabled association endpoint returns HTTP 200 and JSON without a
redirect before enabling HTTPS link sharing in the application.

The Android association uses the public Play App Signing fingerprint
confirmed by the owner. The Apple template requires the verified Team ID or
App ID prefix for this bundle. Replace the marker in the template and save
the result as `public/.well-known/apple-app-site-association` only after the
identifier is confirmed. Enable Associated Domains for the signed Apple app.

The fallback serves identical branded HTML for all matching tokens and
performs no backend lookup. Its optional Open button accepts only a canonical
opaque token and passes it to Mitzone. Account access, discoverability, and
blocking are checked inside the app by the existing authenticated lookup.

Build with `ENABLE_HTTPS_PROFILE_LINKS=true` once the canonical fallback and
association endpoints have been approved and deployed. Existing custom-scheme
profile links remain supported. Website deployment requires separate approval.
