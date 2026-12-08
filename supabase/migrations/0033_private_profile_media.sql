-- One current image per owner and kind. Account deletion cascades through profiles.
create table public.profile_media (
  owner_id uuid not null references public.profiles(id) on delete cascade,
  kind text not null check (kind in ('avatar', 'cover')),
  png bytea not null check (octet_length(png) between 45 and 1572864),
  offset_x double precision not null default 0 check (offset_x between -1 and 1),
  offset_y double precision not null default 0 check (offset_y between -1 and 1),
  primary key (owner_id, kind)
);
alter table public.profile_media enable row level security;
revoke all on public.profile_media from public, anon, authenticated, service_role;

-- Accept only the pixel-data PNG subset emitted by the app. PNG ancillary
-- chunks, including EXIF, GPS, text, ICC profiles and comments, are rejected.
create function public.profile_media_png_is_safe(png bytea)
returns boolean language plpgsql immutable strict set search_path = '' as $$
declare
  total integer := octet_length(png);
  pos integer := 8;
  length bigint;
  tag bytea;
  width bigint;
  height bigint;
  has_data boolean := false;
begin
  if total < 45 or total > 1572864 or
      substring(png from 1 for 8) <> decode('89504e470d0a1a0a', 'hex') then
    return false;
  end if;
  while pos <= total - 12 loop
    length := get_byte(png,pos)::bigint * 16777216 + get_byte(png,pos+1) * 65536 +
      get_byte(png,pos+2) * 256 + get_byte(png,pos+3);
    if length > total - pos - 12 then return false; end if;
    tag := substring(png from pos+5 for 4);
    if pos = 8 then
      if length <> 13 or tag <> decode('49484452', 'hex') then return false; end if;
      width := get_byte(png,16)::bigint * 16777216 + get_byte(png,17)*65536 +
        get_byte(png,18)*256 + get_byte(png,19);
      height := get_byte(png,20)::bigint * 16777216 + get_byte(png,21)*65536 +
        get_byte(png,22)*256 + get_byte(png,23);
      if width not between 1 and 1200 or height not between 1 and 1200 or
        get_byte(png,24) <> 8 or get_byte(png,25) not in (2,6) or
        get_byte(png,26) <> 0 or get_byte(png,27) <> 0 or get_byte(png,28) <> 0 then
        return false;
      end if;
    elsif tag = decode('49444154', 'hex') then
      has_data := has_data or length > 0;
    elsif tag = decode('49454e44', 'hex') then
      return has_data and length = 0 and pos + 12 = total;
    else
      return false;
    end if;
    pos := pos + length::integer + 12;
  end loop;
  return false;
end;
$$;
revoke all on function public.profile_media_png_is_safe(bytea) from public, anon, authenticated, service_role;

create function public.read_profile_media(p_owner uuid, p_kind text)
returns jsonb language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('png', encode(m.png, 'base64'), 'x', m.offset_x, 'y', m.offset_y)
  from public.profile_media m
  where auth.uid() is not null and m.owner_id = p_owner and m.kind = p_kind
    and (p_owner = auth.uid() or (p_kind = 'avatar' and exists (
      select 1 from public.get_public_profiles(array[p_owner])
    )));
$$;

create function public.write_my_cover(p_owner uuid, p_png text, p_x double precision default 0, p_y double precision default 0)
returns void language plpgsql security definer set search_path = '' as $$
declare
  owner uuid := auth.uid();
  image bytea;
begin
  if owner is null or owner is distinct from p_owner then raise exception 'Profile ownership mismatch'; end if;
  if p_png is null then
    delete from public.profile_media where owner_id = owner and kind = 'cover';
    return;
  end if;
  if length(p_png) > 2097152 then raise exception 'Image too large'; end if;
  image := decode(p_png, 'base64');
  if not public.profile_media_png_is_safe(image) then raise exception 'Invalid image'; end if;
  insert into public.profile_media(owner_id,kind,png,offset_x,offset_y)
  values(owner,'cover',image,p_x,p_y)
  on conflict(owner_id,kind) do update set png = excluded.png,
    offset_x = excluded.offset_x, offset_y = excluded.offset_y;
end;
$$;

create function public.reposition_my_cover(p_owner uuid, p_x double precision, p_y double precision)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if auth.uid() is null or auth.uid() is distinct from p_owner then raise exception 'Profile ownership mismatch'; end if;
  update public.profile_media set offset_x = p_x, offset_y = p_y
  where owner_id = auth.uid() and kind = 'cover';
  if not found then raise exception 'Cover unavailable'; end if;
end;
$$;

-- Save profile fields and replace the avatar in the same transaction.
create function public.save_my_profile_with_avatar(p_profile jsonb, p_png text)
returns void language plpgsql security definer set search_path = '' as $$
declare
  owner uuid := auth.uid();
  image bytea;
  fields public.profiles;
begin
  if owner is null or p_profile->>'id' is distinct from owner::text then
    raise exception 'Profile ownership mismatch';
  end if;
  if p_png is null or length(p_png) > 2097152 then raise exception 'Invalid image'; end if;
  image := decode(p_png, 'base64');
  if not public.profile_media_png_is_safe(image) then raise exception 'Invalid image'; end if;
  fields := jsonb_populate_record(null::public.profiles, p_profile);
  update public.profiles set display_name = fields.display_name, bio = fields.bio,
    city = fields.city, languages = fields.languages, interests = fields.interests,
    connection_goal = fields.connection_goal, avatar_uri = 'mitzone:avatar',
    updated_at = now()
  where id = owner;
  if not found then raise exception 'Profile unavailable'; end if;
  insert into public.profile_media(owner_id,kind,png)
  values(owner,'avatar',image)
  on conflict(owner_id,kind) do update set png = excluded.png;
end;
$$;

revoke all on function public.read_profile_media(uuid,text),
  public.write_my_cover(uuid,text,double precision,double precision),
  public.reposition_my_cover(uuid,double precision,double precision),
  public.save_my_profile_with_avatar(jsonb,text) from public, anon, authenticated, service_role;
grant execute on function public.read_profile_media(uuid,text),
  public.write_my_cover(uuid,text,double precision,double precision),
  public.reposition_my_cover(uuid,double precision,double precision),
  public.save_my_profile_with_avatar(jsonb,text) to authenticated;
