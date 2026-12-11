-- Use the existing per-message notification and its recipient-scoped Realtime feed.
-- Older notifications keep their original read state. Only new messages have
-- an exact message identifier and enter the new unread counter.
alter table public.notifications
  add column message_id uuid references public.messages(id) on delete cascade,
  add column message_read_at timestamptz;
create unique index notifications_message_unique on public.notifications(message_id)
  where message_id is not null;
create index notifications_unread_message_recipient on public.notifications(recipient_user_id)
  where message_id is not null and message_read_at is null;

create or replace function public.send_message(p_conversation_id uuid,p_body text,p_client_message_id text)
returns public.messages language plpgsql security definer set search_path=public,pg_temp as $$
declare c public.conversations; existing public.messages; result public.messages;
begin
  if auth.uid() is null or char_length(trim(p_body))=0 or char_length(p_body)>2000 then raise exception 'invalid message'; end if;
  select * into c from conversations where id=p_conversation_id;
  if not found then raise exception 'conversation unavailable'; end if;
  perform lock_relationship_pair(c.user_a_id,c.user_b_id);
  if not can_access_connection(c.connection_id) then raise exception 'conversation unavailable'; end if;
  select * into existing from messages where sender_user_id=auth.uid() and client_message_id=p_client_message_id;
  if existing.id is not null then
    if existing.conversation_id<>c.id then raise exception 'message identifier belongs to another conversation'; end if;
    return existing;
  end if;
  insert into messages(conversation_id,sender_user_id,body,client_message_id)
    values(c.id,auth.uid(),trim(p_body),p_client_message_id) returning * into result;
  update conversations set last_message_at=result.created_at where id=c.id;
  insert into notifications(recipient_user_id,type,actor_user_id,entity_id,destination,message_id)
    values(case when c.user_a_id=auth.uid() then c.user_b_id else c.user_a_id end,'newMessage',auth.uid(),c.id::text,'/app/chat/'||c.id::text,result.id) on conflict do nothing;
  return result;
end;
$$;

create or replace function public.save_my_profile_with_avatar(p_profile jsonb, p_png text)
returns void language plpgsql security definer set search_path = '' as $$
declare
  owner uuid := auth.uid();
  image bytea;
  fields public.profiles;
begin
  if owner is null or p_profile->>'id' is distinct from owner::text then
    raise exception 'Profile ownership mismatch';
  end if;
  if p_png is not null then
    if length(p_png) > 2097152 then raise exception 'Invalid image'; end if;
    image := decode(p_png, 'base64');
    if not public.profile_media_png_is_safe(image) then raise exception 'Invalid image'; end if;
  end if;
  fields := jsonb_populate_record(null::public.profiles, p_profile);
  update public.profiles set display_name = fields.display_name, bio = fields.bio,
    city = fields.city, languages = fields.languages, interests = fields.interests,
    connection_goal = fields.connection_goal, avatar_uri = case when image is not null then 'mitzone:avatar' end,
    updated_at = now()
  where id = owner;
  if not found then raise exception 'Profile unavailable'; end if;
  if image is null then
    delete from public.profile_media where owner_id=owner and kind='avatar';
  else
    insert into public.profile_media(owner_id,kind,png)
    values(owner,'avatar',image)
    on conflict(owner_id,kind) do update set png = excluded.png;
  end if;
end;
$$;

create function public.count_unread_chat_messages() returns integer
language sql stable security definer set search_path = '' as $$
  select count(*)::integer
  from public.notifications n join public.messages m on m.id=n.message_id
  join public.conversations c on c.id=m.conversation_id
  where n.recipient_user_id=auth.uid() and n.message_read_at is null
    and public.can_access_connection(c.connection_id)
$$;

create function public.read_chat_messages(p_conversation uuid,p_messages uuid[]) returns void
language sql security definer set search_path = '' as $$
  update public.notifications n set message_read_at=now(),read_at=coalesce(n.read_at,now())
  from public.messages m join public.conversations c on c.id=m.conversation_id
  where n.message_id=m.id and m.id=any(p_messages) and c.id=p_conversation
    and n.recipient_user_id=auth.uid() and n.message_read_at is null
    and public.can_access_connection(c.connection_id)
$$;

create function public.claim_message_push(p_id uuid) returns boolean
language sql security definer set search_path = '' as $$
  with claimed as (
    update public.notifications n set push_claimed_at=now()
    from public.messages m join public.conversations c on c.id=m.conversation_id
      join public.connections x on x.id=c.connection_id
    where n.id=p_id and n.type='newMessage' and n.message_id=m.id
      and n.message_read_at is null and n.push_claimed_at is null
      and x.terminated_at is null
      and n.recipient_user_id in (c.user_a_id,c.user_b_id)
      and n.recipient_user_id<>m.sender_user_id
      and not exists (select 1 from public.blocks b
        where (b.blocker_user_id=c.user_a_id and b.blocked_user_id=c.user_b_id)
          or (b.blocker_user_id=c.user_b_id and b.blocked_user_id=c.user_a_id))
    returning 1
  ) select exists(select 1 from claimed)
$$;
revoke all on function public.count_unread_chat_messages(),
  public.read_chat_messages(uuid,uuid[]), public.claim_message_push(uuid)
  from public, anon, authenticated;
grant execute on function public.count_unread_chat_messages(),
  public.read_chat_messages(uuid,uuid[]) to authenticated;
grant execute on function public.claim_message_push(uuid) to service_role;
