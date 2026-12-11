create table public.moments (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null references auth.users(id) on delete cascade,
  kind text not null check (kind in ('place','event')),
  google_place_id text,
  visit_key bytea not null check (octet_length(visit_key)=32),
  saved_on date not null,
  verification text not null default 'presence_confirmed_nearby'
    check (verification = 'presence_confirmed_nearby'),
  personal_title text check (char_length(personal_title) between 1 and 100),
  personal_description text check (char_length(personal_description) between 1 and 1000),
  unique(owner_id,visit_key),
  check ((kind='place' and google_place_id is not null) or
         (kind='event' and google_place_id is null))
);
create index moments_owner_chronology on public.moments(owner_id,saved_on desc,id desc);
alter table public.moments enable row level security;
revoke all on public.moments from public, anon, authenticated, service_role;
grant select(id,kind,google_place_id,saved_on,verification,personal_title,personal_description),
  update(personal_title,personal_description), delete on public.moments to authenticated;
create policy moments_owner_read on public.moments for select to authenticated
  using (owner_id=auth.uid());
create policy moments_owner_edit_notes on public.moments for update to authenticated
  using (owner_id=auth.uid()) with check (owner_id=auth.uid());
create policy moments_owner_delete on public.moments for delete to authenticated
  using (owner_id=auth.uid());

-- The Edge Function verifies the authenticated caller, canonical provider
-- response, fresh fix and venue distance before calling this service-only RPC.
-- Recheck under the same lock as Stop and refresh before recording a Moment.
create function public.save_confirmed_moment(
  p_owner uuid, p_lease uuid, p_cell text, p_kind text, p_canonical_id text,
  p_personal_title text default null, p_personal_description text default null
) returns uuid
language plpgsql security definer set search_path = '' as $$
declare
  stamp timestamptz;
  active_lease public.presence_evidence;
  fingerprint bytea;
  saved uuid;
begin
  if p_kind is null or p_kind not in ('place','event')
    or p_canonical_id is null or length(p_canonical_id)>256 or p_canonical_id !~ '^[A-Za-z0-9_-]+$'
    or p_owner is null or p_lease is null or p_cell is null then
    raise exception 'Moment unavailable';
  end if;
  perform pg_advisory_xact_lock(hashtextextended('presence:'||p_owner::text,0));
  stamp := clock_timestamp();
  select p.* into active_lease from public.presence_evidence p
    where p.id=p_lease and p.subject_user_id=p_owner
      and p.source='geolocation' and p.consent_scope='foreground-explicit'
      and p.context_id=p_cell and p.expires_at>stamp
      and p.observed_end between stamp-interval '90 seconds' and stamp;
  if not found then raise exception 'Presence is unavailable'; end if;

  -- This key is scoped to a lease and a provider namespace. It stores neither
  -- the lease ID nor a reusable Ticketmaster event identifier.
  fingerprint := sha256(convert_to(p_lease::text||':'||p_kind||':'||p_canonical_id,'UTF8'));
  insert into public.moments(owner_id,kind,google_place_id,visit_key,saved_on,personal_title,personal_description)
    values(p_owner,p_kind,case when p_kind='place' then p_canonical_id end,fingerprint,
      (stamp at time zone 'UTC')::date,nullif(btrim(p_personal_title),''),nullif(btrim(p_personal_description),''))
    on conflict(owner_id,visit_key) do nothing returning id into saved;
  if saved is null then
    select id into saved from public.moments where owner_id=p_owner and visit_key=fingerprint;
  end if;
  return saved;
end;
$$;
revoke all on function public.save_confirmed_moment(uuid,uuid,text,text,text,text,text)
  from public, anon, authenticated, service_role;
grant execute on function public.save_confirmed_moment(uuid,uuid,text,text,text,text,text) to service_role;
