# Expired foreground Presence cleanup proposal

The Staging read-only check on December 9, 2026 found five expired geolocation
rows, four older than one day. There was no `cron.job` relation. Presence
expiry is already an eligibility boundary. The proposed cleanup removes old
rows from storage after that boundary.

## Proposed schedule

Enable Supabase Cron on Staging after approval and schedule one database-only
job every 15 minutes. Use zero grace after `expires_at` and delete up to 1,000
expired geolocation rows at a time. Normal retention is the existing
30-minute lease plus up to 15 minutes after expiry. The grace window can be
longer during a scheduler outage, lock contention, or a backlog. Existing Stop
continues to delete immediately. Track job status and expired-row counts.

The proposed job body is:

```sql
with expired as (
  select id from public.presence_evidence
  where source = 'geolocation' and expires_at <= statement_timestamp()
  order by expires_at
  limit 1000
  for update skip locked
)
delete from public.presence_evidence p using expired
where p.id = expired.id
  and p.source = 'geolocation'
  and p.expires_at <= statement_timestamp();
```

The predicate excludes active leases. Expired leases cannot refresh or renew.
Existing encounter evidence FKs use `ON DELETE SET NULL`, which retains
derived encounters and their request and connection references. Moments have
no foreign key to evidence. The job has no external credentials or network
dependencies. Keep the job and any supporting index in a separate change.
Enable, schedule, and verify it only after separate approval, with a
disposable local test covering active, expired, and unrelated evidence.

[Supabase Cron documentation](https://supabase.com/docs/guides/cron)
