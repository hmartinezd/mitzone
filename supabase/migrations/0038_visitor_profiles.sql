-- NULL preserves the field's pre-migration audience for existing profiles.
create table public.profile_visibility (
  owner_id uuid primary key references public.profiles(id) on delete cascade,
  avatar text check (avatar in ('discoverable', 'connections', 'private')),
  cover text check (cover in ('discoverable', 'connections', 'private')),
  bio text check (bio in ('discoverable', 'connections', 'private')),
  city text check (city in ('discoverable', 'connections', 'private')),
  interests text check (interests in ('discoverable', 'connections', 'private'))
);
alter table public.profile_visibility enable row level security;
revoke all on public.profile_visibility from public, anon, authenticated;
grant select, insert, update on public.profile_visibility to authenticated;
create policy owner_visibility on public.profile_visibility for all to authenticated
  using (auth.uid() = owner_id) with check (auth.uid() = owner_id);

create function public.visitor_field_visible(
  preference text, connected boolean, legacy boolean
) returns boolean language sql immutable set search_path = '' as $$
  select case preference when 'discoverable' then true
    when 'connections' then connected when 'private' then false else legacy end
$$;

-- Every visitor read resolves its target through the same authenticated check.
create function public.get_visitor_profile(p_peer uuid default null, p_username text default null)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  viewer uuid := auth.uid();
  target uuid;
  person public.profiles;
  handle public.friend_handles;
  prefs public.profile_visibility;
  connected uuid;
  moment uuid;
  pending public.connection_requests;
  legacy boolean;
  show_avatar boolean;
  show_cover boolean;
  show_interests boolean;
begin
  if viewer is null or (p_peer is null) = (p_username is null) then return null; end if;
  if p_peer is null then
    select h.user_id into target from public.friend_handles h
      where h.username = lower(trim(p_username)) and h.discoverable;
  else
    target := p_peer;
  end if;
  if target is null or target = viewer or exists (
    select 1 from public.blocks b where
      (b.blocker_user_id = viewer and b.blocked_user_id = target)
      or (b.blocker_user_id = target and b.blocked_user_id = viewer)
  ) then return null; end if;
  select c.id into connected from public.connections c where c.terminated_at is null
    and c.user_a_id = least(viewer,target) and c.user_b_id = greatest(viewer,target);
  select e.id into moment from public.encounters e
    where ((e.user_a = viewer and e.user_b = target) or (e.user_b = viewer and e.user_a = target))
      and public.is_actionable_encounter(e.id,target)
    order by e.overlap_end desc limit 1;
  select r.* into pending from public.connection_requests r
    where r.status = 'pending' and r.invalidated_at is null
      and ((r.sender_user_id = viewer and r.recipient_user_id = target)
        or (r.sender_user_id = target and r.recipient_user_id = viewer))
      and (r.encounter_id is null or public.is_actionable_encounter(r.encounter_id,target))
    limit 1;
  legacy := connected is not null or moment is not null;
  if p_peer is not null and not legacy and pending.id is null then return null; end if;
  select * into person from public.profiles p where p.id = target;
  if not found then return null; end if;
  select * into handle from public.friend_handles h where h.user_id = target and h.discoverable;
  select * into prefs from public.profile_visibility v where v.owner_id = target;
  show_avatar := public.visitor_field_visible(prefs.avatar,connected is not null,legacy);
  show_cover := public.visitor_field_visible(prefs.cover,connected is not null,false);
  show_interests := public.visitor_field_visible(prefs.interests,connected is not null,false)
    and jsonb_typeof(person.interests)='array';
  return jsonb_build_object(
    'peer_id',target,'display_name',person.display_name,'username',handle.username,
    'avatar_uri',case when show_avatar then person.avatar_uri end,
    'cover',show_cover and exists(select 1 from public.profile_media m where m.owner_id=target and m.kind='cover'),
    'bio',case when public.visitor_field_visible(prefs.bio,connected is not null,legacy) then person.bio end,
    'city',case when public.visitor_field_visible(prefs.city,connected is not null,legacy) then person.city end,
    'interests',case when show_interests then to_jsonb(person.interests) end,
    'common_interests',case when show_interests then (
      select coalesce(jsonb_agg(value order by value),'[]'::jsonb) from (
        select distinct interest.value from jsonb_array_elements_text(person.interests) as interest(value)
          join public.profiles own on own.id=viewer
          where exists(select 1 from jsonb_array_elements_text(case when jsonb_typeof(own.interests)='array' then own.interests else '[]'::jsonb end) mine(value)
            where lower(trim(mine.value))=lower(trim(interest.value)))
      ) shared
    ) end,
    'connection_id',connected,
    'incoming_id',case when pending.recipient_user_id=viewer then pending.id end,
    'pending',pending.id is not null,
    'encounter_id',moment
  );
end;
$$;

create function public.read_visitor_media(p_peer uuid, p_username text, p_kind text)
returns jsonb language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('png',encode(m.png,'base64'),'x',m.offset_x,'y',m.offset_y)
  from public.profile_media m
  where m.owner_id = coalesce(p_peer,(select user_id from public.friend_handles
      where username=lower(trim(p_username)) and discoverable))
    and m.kind=p_kind
    and case p_kind
      when 'avatar' then public.get_visitor_profile(p_peer,p_username)->>'avatar_uri' = 'mitzone:avatar'
      when 'cover' then public.get_visitor_profile(p_peer,p_username)->>'cover' = 'true'
      else false end
$$;

-- Existing lists keep their audience and honor explicit field preferences.
create or replace function public.get_public_profiles(p_user_ids uuid[])
returns table(id uuid, display_name text, avatar_uri text, bio text, city text)
language sql stable security definer set search_path = '' as $$
  select p.id,p.display_name,
    case when p.id=auth.uid() then p.avatar_uri else v.data->>'avatar_uri' end,
    case when p.id=auth.uid() then p.bio else v.data->>'bio' end,
    case when p.id=auth.uid() then p.city else v.data->>'city' end
  from public.profiles p
  cross join lateral (select public.get_visitor_profile(p.id,null) as data offset 0) v
  where p.id=any(p_user_ids) and (p.id=auth.uid() or v.data->>'connection_id' is not null
    or v.data->>'encounter_id' is not null)
$$;

create or replace function public.read_profile_media(p_owner uuid, p_kind text)
returns jsonb language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('png',encode(m.png,'base64'),'x',m.offset_x,'y',m.offset_y)
  from public.profile_media m where m.owner_id=p_owner and m.kind=p_kind
    and (p_owner=auth.uid() or (p_kind='avatar' and exists(
      select 1 from public.get_public_profiles(array[p_owner]) p where p.avatar_uri='mitzone:avatar'
    )))
$$;

revoke all on function public.visitor_field_visible(text,boolean,boolean),
  public.get_visitor_profile(uuid,text), public.read_visitor_media(uuid,text,text)
  from public, anon, authenticated;
grant execute on function public.get_visitor_profile(uuid,text),
  public.read_visitor_media(uuid,text,text) to authenticated;
