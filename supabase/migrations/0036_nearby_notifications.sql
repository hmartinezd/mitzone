-- Existing clients only recognize the original notification types. Keep new
-- encounter alerts in their own table while sharing the existing request read state.
create table public.encounter_alerts (
  id uuid primary key default gen_random_uuid(),
  encounter_id uuid not null references public.encounters(id) on delete cascade,
  recipient_user_id uuid not null references auth.users(id) on delete cascade,
  created_at timestamptz not null default now(),
  read_at timestamptz,
  foreground_claimed_at timestamptz,
  unique(encounter_id,recipient_user_id)
);
alter table public.encounter_alerts enable row level security;
revoke all on public.encounter_alerts from public,anon,authenticated,service_role;
grant select on public.encounter_alerts to authenticated;
create index encounter_alerts_unread_recipient_idx
  on public.encounter_alerts(recipient_user_id,created_at desc) where read_at is null;

alter table public.notifications add column foreground_claimed_at timestamptz;

create function public.notify_encounter_participants() returns trigger
language plpgsql security definer set search_path=public,pg_temp as $$
begin
  insert into encounter_alerts(recipient_user_id,encounter_id)
    values (new.user_a,new.id),(new.user_b,new.id) on conflict do nothing;
  return new;
end;
$$;
revoke all on function public.notify_encounter_participants() from public,anon,authenticated;
create trigger notify_encounter_participants after insert on public.encounters
  for each row execute function public.notify_encounter_participants();

create function public.can_read_encounter_alert(p_encounter_id uuid) returns boolean
language sql stable security definer set search_path=public,pg_temp as $$
  select exists(select 1 from encounters e where e.id=p_encounter_id
    and is_actionable_encounter(e.id,case when e.user_a=auth.uid() then e.user_b else e.user_a end));
$$;
revoke all on function public.can_read_encounter_alert(uuid) from public,anon;
grant execute on function public.can_read_encounter_alert(uuid) to authenticated;
create policy "participants read their eligible encounter alerts" on public.encounter_alerts
  for select to authenticated
  using(recipient_user_id=auth.uid() and public.can_read_encounter_alert(encounter_id));

create function public.can_read_request_notification(p_id uuid) returns boolean
language sql stable security definer set search_path=public,pg_temp as $$
  select exists(
    select 1 from notifications n join connection_requests r
      on r.id=case when n.entity_id ~ '^[a-f0-9]{8}(-[a-f0-9]{4}){3}-[a-f0-9]{12}$'
        then n.entity_id::uuid end
    where n.id=p_id and n.type='connectionRequest'
      and n.recipient_user_id=auth.uid() and r.recipient_user_id=auth.uid()
      and r.status='pending' and r.invalidated_at is null
      and (r.encounter_id is null or is_actionable_encounter(r.encounter_id,r.sender_user_id))
      and not exists(select 1 from blocks b
        where (b.blocker_user_id=r.sender_user_id and b.blocked_user_id=r.recipient_user_id)
           or (b.blocker_user_id=r.recipient_user_id and b.blocked_user_id=r.sender_user_id))
  );
$$;
revoke all on function public.can_read_request_notification(uuid) from public,anon;
grant execute on function public.can_read_request_notification(uuid) to authenticated;

-- The existing center keeps its original notification history. This feed only
-- includes currently actionable, unread Nearby items belonging to the caller.
create function public.get_unread_nearby_notifications()
returns table(id uuid,type text,recipient_user_id uuid,created_at timestamptz,entity_id text,
              read_at timestamptz,foreground_claimed_at timestamptz)
language sql stable security invoker set search_path=public,pg_temp as $$
  select a.id,'encounter'::text,a.recipient_user_id,a.created_at,a.encounter_id::text,
    a.read_at,a.foreground_claimed_at
    from encounter_alerts a where a.recipient_user_id=auth.uid() and a.read_at is null
  union all
  select n.id,n.type,n.recipient_user_id,n.created_at,n.entity_id,n.read_at,n.foreground_claimed_at
    from notifications n where n.recipient_user_id=auth.uid() and n.read_at is null
      and n.type='connectionRequest' and can_read_request_notification(n.id)
  order by created_at desc;
$$;

-- Claiming an alert does not change its badge state. The guarded row update
-- is atomic so two foreground devices cannot both claim the same alert.
create function public.claim_nearby_notification(p_id uuid,p_type text) returns boolean
language plpgsql security definer set search_path=public,pg_temp as $$
begin
  if p_type='encounter' then
    update encounter_alerts set foreground_claimed_at=now()
      where id=p_id and recipient_user_id=auth.uid() and foreground_claimed_at is null
        and read_at is null and can_read_encounter_alert(encounter_id);
  elsif p_type='connectionRequest' then
    update notifications set foreground_claimed_at=now()
      where id=p_id and recipient_user_id=auth.uid() and foreground_claimed_at is null
        and read_at is null and can_read_request_notification(id);
  else return false;
  end if;
  return found;
end;
$$;

create function public.review_nearby_notifications(p_ids uuid[],p_type text) returns void
language plpgsql security definer set search_path=public,pg_temp as $$
begin
  if p_type='encounter' then
    update encounter_alerts set read_at=now()
      where id=any(p_ids) and recipient_user_id=auth.uid() and read_at is null
        and can_read_encounter_alert(encounter_id);
  elsif p_type='connectionRequest' then
    update notifications set read_at=now()
      where id=any(p_ids) and recipient_user_id=auth.uid() and read_at is null
        and can_read_request_notification(id);
  end if;
end;
$$;
revoke all on function public.get_unread_nearby_notifications(),
  public.claim_nearby_notification(uuid,text),public.review_nearby_notifications(uuid[],text) from public,anon;
grant execute on function public.get_unread_nearby_notifications(),
  public.claim_nearby_notification(uuid,text),public.review_nearby_notifications(uuid[],text) to authenticated;

do $$
begin
  alter publication supabase_realtime add table public.encounter_alerts;
  if not exists(select 1 from pg_publication_tables where pubname='supabase_realtime'
    and schemaname='public' and tablename='notifications') then
    alter publication supabase_realtime add table public.notifications;
  end if;
end;
$$;

-- Closing or invalidating a request removes it from both devices' badge
-- promptly, even if the decision was made elsewhere in the app.
create function public.close_request_notification() returns trigger
language plpgsql security definer set search_path=public,pg_temp as $$
begin
  if new.status<>'pending' or new.invalidated_at is not null then
    update notifications set read_at=now()
      where recipient_user_id=new.recipient_user_id and entity_id=new.id::text
        and type='connectionRequest' and read_at is null;
  end if;
  return new;
end;
$$;
revoke all on function public.close_request_notification() from public,anon,authenticated;
create trigger close_request_notification after update of status,invalidated_at
  on public.connection_requests for each row execute function public.close_request_notification();

-- Direct-request notifications carry an opaque request ID. Remove the peer's
-- copy when account deletion cascades through the request.
create function public.delete_direct_request_notifications() returns trigger
language plpgsql security definer set search_path=public,pg_temp as $$
begin
  delete from notifications where entity_id=old.id::text
    and type in ('connectionRequest','connectionAccepted')
    and recipient_user_id in (old.sender_user_id,old.recipient_user_id);
  return old;
end;
$$;
revoke all on function public.delete_direct_request_notifications() from public,anon,authenticated;
create trigger delete_direct_request_notifications after delete on public.connection_requests
  for each row when (old.encounter_id is null)
  execute function public.delete_direct_request_notifications();
