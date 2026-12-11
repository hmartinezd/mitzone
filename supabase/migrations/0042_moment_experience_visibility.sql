alter table public.moments add column visibility text not null default 'only_me'
  check (visibility in ('only_me','only_friends','all_users'));
grant select(visibility),update(visibility) on public.moments to authenticated;
-- The existing owner-only table policies still govern direct access and edits.

create function public.experience_profile_owner(p_peer uuid,p_username text)
returns uuid language sql stable security definer set search_path='' as $$
  select (public.get_visitor_profile(p_peer,p_username)->>'peer_id')::uuid
$$;

create function public.experience_visible(p_owner uuid,p_authorized_owner uuid,p_visibility text)
returns boolean language sql stable security definer set search_path='' as $$
  select auth.uid() is not null and p_owner=p_authorized_owner
    and not exists(select 1 from public.moment_photo_account_deletions where owner_id=p_owner)
    and (p_visibility='all_users' or (p_visibility='only_friends' and exists(
      select 1 from public.connections c
        where c.user_a_id=least(auth.uid(),p_owner) and c.user_b_id=greatest(auth.uid(),p_owner)
          and c.terminated_at is null and public.can_access_connection(c.id)
    )))
$$;

create function public.list_visitor_experiences(p_peer uuid,p_username text,p_offset integer default 0)
returns table(id uuid,kind text,saved_on date,verification text,personal_title text,
  personal_description text,photo_count integer,cover_id uuid,cover_revision uuid)
language sql stable security definer set search_path='' as $$
  with authorized as materialized (
    select public.experience_profile_owner(p_peer,p_username) as owner_id
  ), visible as (
    select m.id,m.kind,m.saved_on,m.verification,m.personal_title,m.personal_description
    from public.moments m join authorized a on m.owner_id=a.owner_id
    where public.experience_visible(m.owner_id,a.owner_id,m.visibility)
    order by m.saved_on desc,m.id desc
    offset greatest(0,coalesce(p_offset,0)) limit 13
  )
  select v.id,v.kind,v.saved_on,v.verification,v.personal_title,v.personal_description,
    coalesce(photos.total,0),photos.id,photos.revision
  from visible v
  left join lateral (
    select p.id,p.revision,count(*) over()::integer as total from public.moment_photos p
      where p.moment_id=v.id order by p.is_cover desc,p.position limit 1
  ) photos on true
  order by v.saved_on desc,v.id desc
$$;

create function public.list_visitor_experience_photos(p_moment uuid,p_peer uuid,p_username text)
returns table(id uuid,revision uuid,is_cover boolean)
language sql stable security definer set search_path='' as $$
  with authorized as materialized (
    select public.experience_profile_owner(p_peer,p_username) as owner_id
  )
  select p.id,p.revision,p.id=first_value(p.id) over(order by p.is_cover desc,p.position)
  from public.moment_photos p join public.moments m on m.id=p.moment_id
    join authorized a on a.owner_id=m.owner_id
  where m.id=p_moment and public.experience_visible(m.owner_id,a.owner_id,m.visibility)
  order by p.position
$$;

create function public.resolve_visitor_experience_photo(p_photo uuid,p_peer uuid,p_username text)
returns uuid language sql stable security definer set search_path='' as $$
  with authorized as materialized (
    select public.experience_profile_owner(p_peer,p_username) as owner_id
  )
  select p.revision from public.moment_photos p join public.moments m on m.id=p.moment_id
    join authorized a on a.owner_id=m.owner_id
  where p.id=p_photo and public.experience_visible(m.owner_id,a.owner_id,m.visibility)
$$;

revoke all on function public.experience_profile_owner(uuid,text),public.experience_visible(uuid,uuid,text),
  public.list_visitor_experiences(uuid,text,integer),public.list_visitor_experience_photos(uuid,uuid,text),
  public.resolve_visitor_experience_photo(uuid,uuid,text) from public,anon,authenticated,service_role;
grant execute on function public.list_visitor_experiences(uuid,text,integer),
  public.list_visitor_experience_photos(uuid,uuid,text),public.resolve_visitor_experience_photo(uuid,uuid,text)
  to authenticated;
