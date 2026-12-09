-- A null encounter ID identifies a direct connection. No encounter is synthesized.
alter table public.connection_requests alter column encounter_id drop not null;
alter table public.connections alter column encounter_id drop not null;
alter table public.connection_requests add constraint direct_requests_have_no_context
  check (encounter_id is not null or context_id is null);
alter table public.connections add constraint direct_connections_have_no_context
  check (encounter_id is not null or context_id is null);

-- Existing profiles remain undiscoverable until their owner explicitly opts in.
create table public.friend_handles (
  user_id uuid primary key references public.profiles(id) on delete cascade,
  username text not null unique check (username ~ '^[a-z0-9_]{3,24}$'),
  share_token uuid not null unique default gen_random_uuid(),
  discoverable boolean not null default true
);
alter table public.friend_handles enable row level security;
revoke all on public.friend_handles from public, anon, authenticated, service_role;

create function public.my_friend_handle() returns table(username text, share_token uuid, discoverable boolean)
language sql stable security definer set search_path=public,pg_temp as $$
  select h.username,h.share_token,h.discoverable from friend_handles h where h.user_id=auth.uid();
$$;

create function public.set_friend_handle(p_username text,p_discoverable boolean) returns void
language plpgsql security definer set search_path=public,pg_temp as $$
begin
  if auth.uid() is null then raise exception 'authentication required'; end if;
  insert into friend_handles as h(user_id,username,discoverable)
    values(auth.uid(),lower(trim(p_username)),p_discoverable)
  on conflict(user_id) do update set discoverable=excluded.discoverable
    where h.username=excluded.username;
  if not found then raise exception 'username cannot be changed'; end if;
end;
$$;

create function public.find_friend(p_username text default null,p_share_token uuid default null)
returns table(username text,display_name text)
language sql stable security definer set search_path=public,pg_temp as $$
  select h.username,p.display_name from friend_handles h join profiles p on p.id=h.user_id
  where auth.uid() is not null and h.user_id<>auth.uid() and h.discoverable
    and ((p_share_token is null and h.username=lower(trim(p_username)))
      or (p_username is null and h.share_token=p_share_token))
    and not exists(select 1 from blocks b
      where (b.blocker_user_id=auth.uid() and b.blocked_user_id=h.user_id)
         or (b.blocked_user_id=auth.uid() and b.blocker_user_id=h.user_id));
$$;

create index direct_requests_sender_created_idx on public.connection_requests(sender_user_id,created_at)
  where encounter_id is null;

create function public.send_direct_connection_request(p_username text) returns void
language plpgsql security definer set search_path=public,pg_temp as $$
declare me uuid:=auth.uid(); target uuid; request_id uuid;
begin
  if me is null then raise exception 'authentication required'; end if;
  -- Serialize sends from the same account to enforce a quota across different pairs.
  perform pg_advisory_xact_lock(hashtextextended('direct-send:'||me::text,0));
  select h.user_id into target from friend_handles h where h.username=lower(trim(p_username));
  if target is null or target=me then raise exception 'profile unavailable'; end if;
  perform lock_relationship_pair(me,target);
  perform 1 from friend_handles h where h.user_id=target and h.discoverable for share;
  if not found or exists(select 1 from blocks b
    where (b.blocker_user_id=me and b.blocked_user_id=target)
       or (b.blocker_user_id=target and b.blocked_user_id=me)) then
    raise exception 'profile unavailable';
  end if;
  if exists(select 1 from connections where user_a_id=least(me,target)
    and user_b_id=greatest(me,target) and terminated_at is null) then
    raise exception 'already connected';
  end if;
  update connection_requests r set invalidated_at=now()
    where r.status='pending' and r.invalidated_at is null and r.encounter_id is not null
      and ((r.sender_user_id=me and r.recipient_user_id=target)
        or (r.sender_user_id=target and r.recipient_user_id=me))
      and not is_actionable_encounter(r.encounter_id,target);
  if exists(select 1 from connection_requests where status='pending' and invalidated_at is null
    and ((sender_user_id=me and recipient_user_id=target)
      or (sender_user_id=target and recipient_user_id=me))) then
    raise exception 'request already pending';
  end if;
  if (select count(*) from connection_requests where sender_user_id=me and encounter_id is null
      and created_at>now()-interval '1 day')>=10
    or exists(select 1 from connection_requests where sender_user_id=me and recipient_user_id=target
      and encounter_id is null and created_at>now()-interval '7 days') then
    raise exception 'request limit reached';
  end if;
  insert into connection_requests(sender_user_id,recipient_user_id) values(me,target)
    returning id into request_id;
  insert into notifications(recipient_user_id,type,actor_user_id,entity_id,destination)
    values(target,'connectionRequest',me,request_id::text,'/app/nearby?section=requests');
end;
$$;

create function public.direct_request_sender(p_request_id uuid) returns text
language sql stable security definer set search_path=public,pg_temp as $$
  select p.display_name from connection_requests r join profiles p on p.id=r.sender_user_id
  where r.id=p_request_id and r.recipient_user_id=auth.uid() and r.encounter_id is null
    and r.status='pending' and r.invalidated_at is null
    and not exists(select 1 from blocks b
      where (b.blocker_user_id=r.sender_user_id and b.blocked_user_id=r.recipient_user_id)
         or (b.blocked_user_id=r.sender_user_id and b.blocker_user_id=r.recipient_user_id));
$$;

revoke all on function public.my_friend_handle(),public.set_friend_handle(text,boolean),
  public.find_friend(text,uuid),public.send_direct_connection_request(text),
  public.direct_request_sender(uuid) from public,anon;
grant execute on function public.my_friend_handle(),public.set_friend_handle(text,boolean),
  public.find_friend(text,uuid),public.send_direct_connection_request(text),
  public.direct_request_sender(uuid) to authenticated;

-- Existing acceptance still requires the recipient and the pair lock. Direct
-- requests skip just the encounter check, and keep symmetric block enforcement.
create or replace function public.accept_connection_request(p_request_id uuid)
returns public.connection_requests language plpgsql security definer set search_path=public,pg_temp as $$
declare r public.connection_requests;
begin
  select * into r from connection_requests where id=p_request_id;
  if not found or auth.uid() is null or r.recipient_user_id<>auth.uid() then raise exception 'request unavailable'; end if;
  perform lock_relationship_pair(r.sender_user_id,r.recipient_user_id);
  select * into r from connection_requests where id=p_request_id and recipient_user_id=auth.uid()
    and status='pending' and invalidated_at is null for update;
  if not found then raise exception 'request unavailable'; end if;
  if (r.encounter_id is not null and not is_actionable_encounter(r.encounter_id,r.sender_user_id))
    or exists(select 1 from blocks b
      where (b.blocker_user_id=r.sender_user_id and b.blocked_user_id=r.recipient_user_id)
         or (b.blocker_user_id=r.recipient_user_id and b.blocked_user_id=r.sender_user_id))
    then raise exception 'request unavailable'; end if;
  update connection_requests set status='accepted',responded_at=now() where id=r.id returning * into r;
  insert into connections(user_a_id,user_b_id,encounter_id,context_id)
    values(least(r.sender_user_id,r.recipient_user_id),greatest(r.sender_user_id,r.recipient_user_id),r.encounter_id,r.context_id)
    on conflict(user_a_id,user_b_id) where terminated_at is null do nothing;
  insert into notifications(recipient_user_id,type,actor_user_id,entity_id,destination)
    values(r.sender_user_id,'connectionAccepted',auth.uid(),r.id::text,'/app/matches') on conflict do nothing;
  return r;
end;
$$;

create or replace function public.send_connection_request(p_other_user_id uuid,p_encounter_id uuid)
returns public.connection_requests language plpgsql security definer set search_path=public,pg_temp as $$
declare old public.connection_requests; result public.connection_requests;
begin
  if auth.uid() is null or auth.uid()=p_other_user_id then raise exception 'unauthorized'; end if;
  perform lock_relationship_pair(auth.uid(),p_other_user_id);
  if not exists(select 1 from encounters e where e.id=p_encounter_id and e.overlap_end <= now() and e.overlap_end + interval '7 days' > now()
    and ((e.user_a=auth.uid() and e.user_b=p_other_user_id) or (e.user_b=auth.uid() and e.user_a=p_other_user_id)))
    then raise exception 'encounter unavailable'; end if;
  if exists(select 1 from blocks b
    where (b.blocker_user_id=auth.uid() and b.blocked_user_id=p_other_user_id)
       or (b.blocker_user_id=p_other_user_id and b.blocked_user_id=auth.uid())) then raise exception 'blocked'; end if;
  if exists(select 1 from connections where user_a_id=least(auth.uid(),p_other_user_id)
    and user_b_id=greatest(auth.uid(),p_other_user_id) and terminated_at is null) then raise exception 'already connected'; end if;
  select * into old from connection_requests where status='pending' and invalidated_at is null
    and ((sender_user_id=auth.uid() and recipient_user_id=p_other_user_id)
      or (sender_user_id=p_other_user_id and recipient_user_id=auth.uid())) order by created_at limit 1 for update;
  if old.id is not null then
    if old.encounter_id is null then raise exception 'request already pending'; end if;
    if old.sender_user_id=p_other_user_id then return accept_connection_request(old.id); end if;
    return old;
  end if;
  insert into connection_requests(sender_user_id,recipient_user_id,encounter_id)
    values(auth.uid(),p_other_user_id,p_encounter_id) returning * into result;
  insert into notifications(recipient_user_id,type,actor_user_id,entity_id,destination)
    values(p_other_user_id,'connectionRequest',auth.uid(),result.id::text,'/app/matches') on conflict do nothing;
  return result;
end;
$$;

-- Older APKs cast encounter_id to a non-null string. Their existing table
-- queries keep the encounter-only contract. New clients use these scoped feeds.
drop policy "participants read requests" on public.connection_requests;
create policy "participants read encounter requests" on public.connection_requests
  for select to authenticated using(encounter_id is not null and invalidated_at is null
    and auth.uid() in (sender_user_id,recipient_user_id));

drop policy "eligible participants read connections" on public.connections;
create policy "eligible participants read encounter connections" on public.connections
  for select to authenticated using(encounter_id is not null and public.can_access_connection(id));

create function public.list_connection_requests(p_incoming boolean)
returns setof public.connection_requests
language sql stable security definer set search_path=public,pg_temp as $$
  select r.* from connection_requests r where r.invalidated_at is null
    and auth.uid()=case when p_incoming then r.recipient_user_id else r.sender_user_id end
    and not exists(select 1 from blocks b
      where (b.blocker_user_id=r.sender_user_id and b.blocked_user_id=r.recipient_user_id)
         or (b.blocked_user_id=r.sender_user_id and b.blocker_user_id=r.recipient_user_id))
  order by r.created_at desc;
$$;

create function public.list_connections() returns setof public.connections
language sql stable security definer set search_path=public,pg_temp as $$
  select c.* from connections c where auth.uid() in (c.user_a_id,c.user_b_id)
    and public.can_access_connection(c.id);
$$;
revoke all on function public.list_connection_requests(boolean),public.list_connections() from public,anon;
grant execute on function public.list_connection_requests(boolean),public.list_connections() to authenticated;
