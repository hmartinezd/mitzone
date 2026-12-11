# My Moments Photo Memories

Photo Memories uses the Staging preview flags `ENABLE_MY_MOMENTS` and
`ENABLE_MOMENT_PHOTOS`. An existing Moment is enough to add or edit photos.

## Private media

Migration 0041 stores photo identity, order, cover selection, and an immutable
object revision in Postgres. The private `moment-photos` bucket stores both
PNG variants. The authenticated `moment-photos` Edge Function checks owner
access on every operation. It returns binary downloads with private,
non-cacheable response headers. The application reads cover thumbnails in
the diary and full photos in the gallery. The bucket policy closes direct
client reads, writes, and listings. Existing profile and cover photos use
their original media path.

Each Moment holds up to ten photos. Full images are at most 1,200 pixels on
the longest side and 768 KiB. Thumbnails are at most 320 pixels and 48 KiB.
The picker declines full metadata. The shared encoder and server-side PNG
validator strip or reject ancillary PNG chunks.

One completely filled Moment uses approximately 8 MiB of photo payload.
Supabase lists 100 GB of object storage included on Pro and Team, then
$0.0213 per GB-month. Network egress is a separate charge. Database backups
contain the metadata, while object recovery requires a separate Storage
backup strategy. [Supabase pricing](https://supabase.com/pricing) ·
[Backups](https://supabase.com/docs/guides/platform/backups)

## Upload and deletion

A durable ten-minute upload reservation claims a slot before any object write.
The function publishes metadata only after both object uploads succeed.
Replacing a photo swaps in a new immutable revision and queues the previous
one in the same transaction. A failed replacement leaves the previous photo
available. Expired or abandoned reservations become cleanup work.

Deleting a photo or Moment revokes access immediately and queues its objects.
The account-deletion endpoint first fences off new downloads and uploads under
the same lock used for publication. It then deletes the Auth user and the
normal cascade queues all published revisions. The deletion queue survives
these cascades. Failed account deletion can be retried through Account
Settings. Media stays fenced off between attempts.

The separate Staging cleanup job runs every five minutes. It claims at most
20 due revisions and identifies up to 40 older orphan candidates per pass.
It uses the Storage API to remove objects and confirms absence before clearing
the database job. A failed attempt is retried with capped backoff. The orphan
pass skips live revisions, existing reservations, and objects under an hour
old. The existing Presence job has its own schedule.

A future sharing policy can extend the current server access predicate.
The owner-only rule applies to both image variants in Phase 2.
