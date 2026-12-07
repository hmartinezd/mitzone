-- Users can still submit but never browse reports. Staff enrollment is
-- explicit, backend-only, and keyed to a verified auth UUID, not an email claim.
create schema if not exists mitzone_moderation;
revoke all on schema mitzone_moderation from public, anon, authenticated;

create table mitzone_moderation.reviewers (
  user_id uuid primary key references auth.users(id) on delete cascade
);

create table mitzone_moderation.report_alerts (
  report_id uuid primary key references public.reports(id) on delete cascade,
  available_at timestamptz not null default now(),
  attempts integer not null default 0,
  first_attempt_at timestamptz,
  lease_token uuid,
  sent_at timestamptz
);

create index report_alerts_pending_idx on mitzone_moderation.report_alerts (available_at)
  where sent_at is null;

revoke all on all tables in schema mitzone_moderation from public, anon, authenticated, service_role;

create function mitzone_moderation.enqueue_report_alert()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  insert into mitzone_moderation.report_alerts(report_id) values (new.id);
  return new;
end;
$$;
revoke all on function mitzone_moderation.enqueue_report_alert() from public, anon, authenticated, service_role;
create trigger enqueue_staff_alert after insert on public.reports
for each row execute function mitzone_moderation.enqueue_report_alert();

create function public.list_mitzone_reports(p_limit integer default 30, p_before timestamptz default null, p_before_id uuid default null)
returns table (id uuid, created_at timestamptz, reason text, details text, reporter_user_id uuid, reported_user_id uuid)
language plpgsql security definer set search_path = '' as $$
begin
  if not exists (select 1 from mitzone_moderation.reviewers r where r.user_id = auth.uid()) then
    raise exception 'Report review is restricted' using errcode = '42501';
  end if;
  if (p_before is null) <> (p_before_id is null) then
    raise exception 'Both cursor fields must be supplied' using errcode = '22023';
  end if;
  return query select r.id, r.created_at, r.reason, r.details, r.reporter_user_id, r.reported_user_id
    from public.reports r
    where p_before is null or (r.created_at, r.id) < (p_before, p_before_id)
    order by r.created_at desc, r.id desc limit least(greatest(coalesce(p_limit, 30), 1), 100);
end;
$$;

create function public.claim_mitzone_report_alerts(p_limit integer default 10)
returns table (report_id uuid, lease_token uuid) language sql security definer set search_path = '' as $$
  with ready as (
    select q.report_id from mitzone_moderation.report_alerts q
    where q.sent_at is null and q.available_at <= now() and q.attempts < 12
      and (q.first_attempt_at is null or q.first_attempt_at > now() - interval '23 hours')
    order by q.available_at, q.report_id
    limit least(greatest(coalesce(p_limit, 10), 1), 25) for update skip locked
  )
  update mitzone_moderation.report_alerts q
    set attempts = q.attempts + 1, first_attempt_at = coalesce(q.first_attempt_at, now()),
        available_at = now() + interval '10 minutes', lease_token = gen_random_uuid()
    from ready where q.report_id = ready.report_id returning q.report_id, q.lease_token;
$$;

-- No matching lease means a stale worker, not success. The publication itself
-- always uses the same provider idempotency key for this report.
create function public.finish_mitzone_report_alert(p_report_id uuid, p_lease_token uuid)
returns boolean language sql security definer set search_path = '' as $$
  with changed as (
    update mitzone_moderation.report_alerts q
    set sent_at = now(), lease_token = null
    where q.report_id = p_report_id and q.lease_token = p_lease_token and q.sent_at is null
      and q.available_at > now()
    returning 1
  ) select exists (select 1 from changed);
$$;

revoke all on function public.list_mitzone_reports(integer,timestamptz,uuid) from public, anon, authenticated, service_role;
grant execute on function public.list_mitzone_reports(integer,timestamptz,uuid) to authenticated;
revoke all on function public.claim_mitzone_report_alerts(integer) from public, anon, authenticated, service_role;
revoke all on function public.finish_mitzone_report_alert(uuid,uuid) from public, anon, authenticated, service_role;
grant execute on function public.claim_mitzone_report_alerts(integer) to service_role;
grant execute on function public.finish_mitzone_report_alert(uuid,uuid) to service_role;
