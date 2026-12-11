-- Run only with the explicit Staging project target. A named schedule is idempotent.
create extension if not exists pg_cron;
select cron.schedule('mitzone-expired-geolocation-evidence', '7,22,37,52 * * * *', $cleanup$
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
  and p.expires_at <= statement_timestamp()
$cleanup$);
