# My Moments Phase 1

The submitted release has no My Moments entry. Local implementation uses
`ENABLE_MY_MOMENTS=true` only for Staging with the proposed migration
0040 and the `my-moments` function. Activation and deployment require separate
approval. The function uses the existing server-held Google Places and
Ticketmaster credentials.

## Consent and eligibility

On Home, an eligible, explicitly activated or resumed Presence session offers
**Save to My Moments**. The sheet explains location use. Choosing to search or
save makes a bounded one-shot foreground location request. Opening the diary
does not request location. A fresh fix must match the owner's active lease cell,
be within 120 m of the canonical venue, and report accuracy of 65 m or better.
The fix is transient. The application rejects reported mock locations.
Location supplied by a client is not attested proof of physical attendance.
An event additionally requires a supported official status, venue coordinates,
and known start and end times covering the check. Incomplete events are skipped.

The trusted function resolves canonical information at save time. Migration
0040 rechecks lease ownership, consent, recency and expiry under the existing
Presence lock. The service-only write is idempotent for a canonical experience
within a lease. A new activation is a new visit. No encounter is required.

## Storage and later phases

The diary stores an ID, owner, type, UTC save day, a lease-scoped opaque
deduplication key, and an immutable verification outcome. Personal title and
description are separate editable fields. They are blank by default and never
filled from provider text. Google place IDs can be retained. A place name is fetched on
demand for display and never written to the diary. Ticketmaster terms permit
storage only for reasonable periods without specifying a permanent exemption
for event IDs. The private record therefore displays a dated **Saved event**
unless the owner supplies a personal title. It retains no provider-supplied
Ticketmaster ID, title, venue or schedule. A durable event ID or canonical title
would require confirmed provider-specific retention permission. A live
lookup would remain dependent on the event staying available upstream. Canonical names in
the picker are transient. Provider coordinate, photo and address data do not
enter storage. Check the account-specific provider terms before activation.

Owner-only RLS allows reading and deleting. Account deletion cascades from
`auth.users`. Stop does not change saved Moments. Raw Presence cleanup is a
separate concern. The diary ID can later anchor ≤10 ordered media records,
descriptions and separate connection-sharing grants. These capabilities
require their own authorization and are absent from migration 0040.

- [Google Places storage policy](https://developers.google.com/maps/documentation/places/web-service/policies)
- [Ticketmaster Developer Terms](https://www.developer.ticketmaster.com/support/terms-of-use/)
