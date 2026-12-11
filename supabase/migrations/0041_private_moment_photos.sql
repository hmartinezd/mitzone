create table public.moment_photos (
  id uuid primary key default gen_random_uuid(),
  moment_id uuid not null references public.moments(id) on delete cascade,
  position integer not null check (position between 0 and 9),
  is_cover boolean not null default false,
  revision uuid not null unique,
  unique(moment_id, position) deferrable initially deferred
);
create unique index moment_photos_one_cover on public.moment_photos(moment_id) where is_cover;

-- A revision is an immutable server-generated object prefix. The two keys
-- are <revision>/full.png and <revision>/thumbnail.png in the private bucket.
-- This table deliberately survives deletion of the account and Moment.
create table public.moment_photo_jobs (
  revision uuid primary key default gen_random_uuid(),
  owner_id uuid,
  moment_id uuid,
  target_photo uuid,
  expected_revision uuid,
  state text not null check (state in ('upload', 'cleanup')),
  due_at timestamptz not null,
  attempts int not null default 0
);
create index moment_photo_jobs_due on public.moment_photo_jobs(due_at,revision);
create index moment_photo_jobs_moment on public.moment_photo_jobs(moment_id) where state='upload';

create table public.moment_photo_account_deletions (
  owner_id uuid primary key references auth.users(id) on delete cascade
);

alter table public.moment_photos enable row level security;
alter table public.moment_photo_jobs enable row level security;
alter table public.moment_photo_account_deletions enable row level security;
revoke all on public.moment_photos,public.moment_photo_jobs,public.moment_photo_account_deletions
  from public, anon, authenticated, service_role;

-- This bucket is closed to client roles, even if another permissive policy
-- accidentally grants broad access. The Edge function is its only client.
insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
  values('moment-photos','moment-photos',false,786432,array['image/png']);
create policy moment_photo_bucket_server_only on storage.objects
  as restrictive for all to anon, authenticated
  using (bucket_id <> 'moment-photos') with check (bucket_id <> 'moment-photos');

create function public.can_access_moment_photos(p_owner uuid,p_moment uuid)
returns boolean language sql stable security definer set search_path='' as $$
  select exists(select 1 from public.moments m where m.id=p_moment and m.owner_id=p_owner)
    and not exists(select 1 from public.moment_photo_account_deletions d where d.owner_id=p_owner)
$$;

create function public.lock_moment_photo_owner(p_owner uuid)
returns void language sql set search_path='' as $$
  select pg_advisory_xact_lock(hashtextextended('moment-photos:'||p_owner::text,0))
$$;

create function public.begin_moment_photo_account_deletion(p_owner uuid)
returns void language plpgsql security definer set search_path='' as $$
begin
  perform public.lock_moment_photo_owner(p_owner);
  insert into public.moment_photo_account_deletions(owner_id)
    select id from auth.users where id=p_owner on conflict do nothing;
  update public.moment_photo_jobs set state='cleanup',owner_id=null,moment_id=null,
    target_photo=null,expected_revision=null
    where owner_id=p_owner and state='upload';
end
$$;

create function public.list_moment_photos(p_moment uuid)
returns table(id uuid, revision uuid, is_cover boolean)
language sql stable security definer set search_path='' as $$
  select p.id,p.revision,p.id=first_value(p.id) over(order by p.is_cover desc,p.position)
  from public.moment_photos p where p.moment_id=p_moment
    and public.can_access_moment_photos(auth.uid(),p_moment)
  order by p.position
$$;

create function public.moment_photo_summaries(p_moments uuid[])
returns table(moment_id uuid,count integer,cover_id uuid,revision uuid)
language sql stable security definer set search_path='' as $$
  select distinct on (p.moment_id) p.moment_id,
    count(*) over(partition by p.moment_id)::integer,p.id,p.revision
  from public.moment_photos p join public.moments m on m.id=p.moment_id
  where m.id=any(p_moments) and m.owner_id=auth.uid()
    and not exists(select 1 from public.moment_photo_account_deletions d where d.owner_id=auth.uid())
  order by p.moment_id,p.is_cover desc,p.position
$$;

create function public.resolve_moment_photo(p_owner uuid,p_photo uuid)
returns uuid language sql stable security definer set search_path='' as $$
  select p.revision from public.moment_photos p where p.id=p_photo
    and public.can_access_moment_photos(p_owner,p.moment_id)
$$;

create function public.reserve_moment_photo(
  p_owner uuid,p_moment uuid,p_photo uuid,p_png text,p_thumbnail text
) returns uuid language plpgsql security definer set search_path='' as $$
declare
  current_revision uuid;
  job uuid;
  small bytea;
begin
  if length(p_png) not between 1 and 1048576
    or length(p_thumbnail) not between 1 and 65536
    or p_png is null or p_thumbnail is null then raise exception 'Invalid photo'; end if;
  perform public.lock_moment_photo_owner(p_owner);
  perform 1 from public.moments m where m.id=p_moment and m.owner_id=p_owner for update;
  if not found or not public.can_access_moment_photos(p_owner,p_moment) then
    raise exception 'Moment unavailable';
  end if;
  if p_photo is null then
    if (select count(*) from public.moment_photos p where p.moment_id=p_moment)
      + (select count(*) from public.moment_photo_jobs j where j.moment_id=p_moment
         and j.state='upload' and j.target_photo is null and j.due_at>clock_timestamp())>=10 then
      raise exception 'This Moment already has 10 photos or reservations';
    end if;
  else
    select revision into current_revision from public.moment_photos where id=p_photo and moment_id=p_moment;
    if not found then raise exception 'Photo unavailable'; end if;
    if exists(select 1 from public.moment_photo_jobs j where j.target_photo=p_photo
      and j.state='upload' and j.due_at>clock_timestamp()) then raise exception 'Replacement in progress'; end if;
  end if;
  small := decode(p_thumbnail,'base64');
  if not public.profile_media_png_is_safe(decode(p_png,'base64')) or
      not public.profile_media_png_is_safe(small) or
      get_byte(small,18)*256+get_byte(small,19)>320 or
      get_byte(small,22)*256+get_byte(small,23)>320 then raise exception 'Invalid photo'; end if;

  insert into public.moment_photo_jobs(owner_id,moment_id,target_photo,expected_revision,state,due_at)
    values(p_owner,p_moment,p_photo,current_revision,'upload',clock_timestamp()+interval '10 minutes')
    returning revision into job;
  return job;
end
$$;

create function public.finish_moment_photo(p_owner uuid,p_revision uuid)
returns void language plpgsql security definer set search_path='' as $$
declare
  pending public.moment_photo_jobs;
  total int;
begin
  perform public.lock_moment_photo_owner(p_owner);
  select * into pending from public.moment_photo_jobs j
    where j.revision=p_revision and j.owner_id=p_owner and j.state='upload';
  if not found then raise exception 'Upload unavailable'; end if;
  perform 1 from public.moments m where m.id=pending.moment_id and m.owner_id=p_owner for update;
  if not found or not public.can_access_moment_photos(p_owner,pending.moment_id) then
    raise exception 'Moment unavailable';
  end if;
  -- The cleanup worker must not revoke a reservation while it is published.
  delete from public.moment_photo_jobs j where j.revision=p_revision
    and j.state='upload' and j.due_at>clock_timestamp();
  if not found then raise exception 'Upload expired'; end if;

  if pending.target_photo is null then
    select count(*) into total from public.moment_photos p where p.moment_id=pending.moment_id;
    if total>=10 then raise exception 'This Moment already has 10 photos'; end if;
    insert into public.moment_photos(moment_id,position,revision)
      values(pending.moment_id,total,p_revision);
  else
    update public.moment_photos set revision=p_revision
      where id=pending.target_photo and moment_id=pending.moment_id and revision=pending.expected_revision;
    if not found then raise exception 'Photo changed'; end if;
  end if;
end
$$;

create function public.abandon_moment_photo(p_owner uuid,p_revision uuid)
returns void language sql security definer set search_path='' as $$
  update public.moment_photo_jobs set state='cleanup',owner_id=null,moment_id=null,
    target_photo=null,expected_revision=null,due_at=clock_timestamp()+interval '2 minutes'
  where revision=p_revision and owner_id=p_owner and state='upload'
$$;

-- Called by the Moment cascade and on a successful replacement.
create function public.enqueue_old_moment_photo()
returns trigger language plpgsql security definer set search_path='' as $$
begin
  if tg_op='DELETE' or old.revision is distinct from new.revision then
    insert into public.moment_photo_jobs(revision,state,due_at)
      values(old.revision,'cleanup',clock_timestamp()) on conflict do nothing;
  end if;
  return null;
end
$$;
create trigger moment_photo_cleanup
  after delete or update of revision on public.moment_photos
  for each row execute function public.enqueue_old_moment_photo();

create function public.cancel_deleted_moment_uploads()
returns trigger language plpgsql security definer set search_path='' as $$
begin
  update public.moment_photo_jobs set state='cleanup',owner_id=null,moment_id=null,
    target_photo=null,expected_revision=null
    where moment_id=old.id and state='upload';
  return null;
end
$$;
create trigger moment_photo_cancel_uploads
  after delete on public.moments for each row execute function public.cancel_deleted_moment_uploads();

create function public.change_moment_photos(p_owner uuid,p_moment uuid,p_action text,p_photo uuid,p_direction integer)
returns void language plpgsql security definer set search_path='' as $$
declare
  original_position int;
  target int;
begin
  perform public.lock_moment_photo_owner(p_owner);
  perform 1 from public.moments m where m.id=p_moment and m.owner_id=p_owner for update;
  if not found or not public.can_access_moment_photos(p_owner,p_moment) then
    raise exception 'Moment unavailable';
  end if;
  select position into original_position from public.moment_photos where moment_id=p_moment and id=p_photo;
  if not found then raise exception 'Photo unavailable'; end if;
  case p_action
    when 'remove' then
      delete from public.moment_photos where id=p_photo;
      update public.moment_photos set position=position-1 where moment_id=p_moment and position>original_position;
    when 'move' then
      if p_direction is null or p_direction not in (-1,1) then raise exception 'Invalid photo direction'; end if;
      target := original_position+p_direction;
      if exists(select 1 from public.moment_photos where moment_id=p_moment and position=target) then
        update public.moment_photos set position=case when id=p_photo then target else original_position end
          where moment_id=p_moment and (id=p_photo or position=target);
      end if;
    when 'cover' then
      update public.moment_photos set is_cover=false where moment_id=p_moment and is_cover;
      update public.moment_photos set is_cover=true where id=p_photo;
    else raise exception 'Invalid photo operation';
  end case;
end
$$;

create function public.claim_moment_photo_cleanup()
returns table(revision uuid,attempts integer)
language plpgsql security definer set search_path='' as $$
begin
  -- Catch an unusual late upload or failed handoff after an hour. Only scan
  -- this bucket's exact key format and skip live and reserved prefixes.
  insert into public.moment_photo_jobs(revision,state,due_at)
  select distinct k.id,'cleanup',clock_timestamp()
  from (
    select case when o.name ~ '^[a-f0-9]{8}(-[a-f0-9]{4}){3}-[a-f0-9]{12}/(full|thumbnail)\.png$'
      then split_part(o.name,'/',1)::uuid end as id
    from storage.objects o where o.bucket_id='moment-photos'
      and o.created_at<clock_timestamp()-interval '1 hour'
  ) k
  where k.id is not null
    and not exists(select 1 from public.moment_photos p where p.revision=k.id)
    and not exists(select 1 from public.moment_photo_jobs j where j.revision=k.id)
  limit 40 on conflict do nothing;

  return query with ready as (
    select j.revision from public.moment_photo_jobs j where j.due_at<=clock_timestamp()
      order by j.due_at,j.revision limit 20 for update skip locked
  )
  update public.moment_photo_jobs j set state='cleanup',owner_id=null,moment_id=null,
    target_photo=null,expected_revision=null,attempts=j.attempts+1,
    due_at=clock_timestamp()+interval '5 minutes'
  from ready where j.revision=ready.revision returning j.revision,j.attempts;
end
$$;

create function public.finish_moment_photo_cleanup(p_revision uuid,p_attempt int)
returns boolean language plpgsql security definer set search_path='' as $$
begin
  if not exists(select 1 from storage.objects o where o.bucket_id='moment-photos'
    and o.name in (p_revision::text||'/full.png',p_revision::text||'/thumbnail.png')) then
    delete from public.moment_photo_jobs where revision=p_revision and state='cleanup' and attempts=p_attempt;
    return found;
  end if;
  -- Keep the job durable even when the Storage API failed or partially deleted.
  update public.moment_photo_jobs set due_at=clock_timestamp()+
    make_interval(mins=>least(60, 1 << least(attempts, 6)))
    where revision=p_revision and state='cleanup' and attempts=p_attempt;
  return false;
end
$$;

revoke all on function public.can_access_moment_photos(uuid,uuid),public.lock_moment_photo_owner(uuid),
  public.begin_moment_photo_account_deletion(uuid),public.list_moment_photos(uuid),
  public.moment_photo_summaries(uuid[]),public.resolve_moment_photo(uuid,uuid),
  public.reserve_moment_photo(uuid,uuid,uuid,text,text),public.finish_moment_photo(uuid,uuid),
  public.abandon_moment_photo(uuid,uuid),public.enqueue_old_moment_photo(),
  public.cancel_deleted_moment_uploads(),
  public.change_moment_photos(uuid,uuid,text,uuid,integer),public.claim_moment_photo_cleanup(),
  public.finish_moment_photo_cleanup(uuid,int) from public,anon,authenticated,service_role;
grant execute on function public.list_moment_photos(uuid),public.moment_photo_summaries(uuid[]) to authenticated;
grant execute on function public.begin_moment_photo_account_deletion(uuid),public.resolve_moment_photo(uuid,uuid),
  public.reserve_moment_photo(uuid,uuid,uuid,text,text),public.finish_moment_photo(uuid,uuid),
  public.abandon_moment_photo(uuid,uuid),public.change_moment_photos(uuid,uuid,text,uuid,integer),
  public.claim_moment_photo_cleanup(),public.finish_moment_photo_cleanup(uuid,int) to service_role;
