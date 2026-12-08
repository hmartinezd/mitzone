-- Synthetic fixtures are rolled back even when run against approved Staging.
begin;
do $$
declare
  a uuid := gen_random_uuid();
  b uuid := gen_random_uuid();
  outsider uuid := gen_random_uuid();
  encounter uuid;
  png text := 'iVBORw0KGgoAAAANSUhEUgAAAAIAAAABCAIAAAB7QOjdAAAAD0lEQVR4nGMwT2q5st4cAAlcAthBBiX6AAAAAElFTkSuQmCC';
  tagged text := 'iVBORw0KGgoAAAANSUhEUgAAAAIAAAABCAIAAAB7QOjdAAAAFGVYSWZHUFMgbWV0YWRhdGEgZml4dHVyZbJ6rx0AAAAPSURBVHicYzBParmy3hwACVwC2EEGJfoAAAAASUVORK5CYII=';
begin
  if not public.profile_media_png_is_safe(decode(png,'base64')) or
     public.profile_media_png_is_safe(decode(tagged,'base64')) then
    raise exception 'PNG metadata validation failed';
  end if;
  if has_table_privilege('authenticated','public.profile_media','select') or
     has_function_privilege('anon','public.read_profile_media(uuid,text)','execute') then
    raise exception 'Direct or anonymous reads are enabled';
  end if;
  insert into auth.users(id) values (a),(b),(outsider);
  insert into public.profiles(id,display_name) values (a,'Fixture A'),(b,'Fixture B'),(outsider,'Fixture C');
  insert into public.encounters(user_a,user_b,context_id,overlap_start,overlap_end)
    values (least(a,b), greatest(a,b),'profile-media-fixture', now()-interval '10 minutes', now()-interval '5 minutes')
    returning id into encounter;
  insert into public.connections(user_a_id,user_b_id,encounter_id)
    values (least(a,b),greatest(a,b),encounter);
  set local role authenticated;
  perform set_config('request.jwt.claim.sub',a::text,true);
  perform public.write_my_cover(a,png,0,0);
  perform public.reposition_my_cover(a,0.5,-0.25);
  if (public.read_profile_media(a,'cover')->>'x')::numeric is distinct from 0.5 then
    raise exception 'Cover did not persist position';
  end if;
  perform public.save_my_profile_with_avatar(jsonb_build_object(
    'id',a,'display_name','Fixture A','languages','[]'::jsonb,'interests','[]'::jsonb
  ),png);
  begin
    perform public.write_my_cover(b,png,0,0);
    raise exception 'Unexpected cross-owner write';
  exception when raise_exception then
    if sqlerrm <> 'Profile ownership mismatch' then raise; end if;
  end;
  perform set_config('request.jwt.claim.sub',b::text,true);
  if public.read_profile_media(a,'avatar') is null or public.read_profile_media(a,'cover') is not null then
    raise exception 'Peer image permissions incorrect';
  end if;
  perform set_config('request.jwt.claim.sub',outsider::text,true);
  if public.read_profile_media(a,'avatar') is not null then
    raise exception 'Unrelated viewer can read avatar';
  end if;
  reset role;
  insert into public.blocks(blocker_user_id,blocked_user_id) values (a,b);
  set local role authenticated;
  perform set_config('request.jwt.claim.sub',b::text,true);
  if public.read_profile_media(a,'avatar') is not null then
    raise exception 'Blocked viewer can read avatar';
  end if;
  perform set_config('request.jwt.claim.sub',a::text,true);
  perform public.write_my_cover(a,null,0,0);
  if public.read_profile_media(a,'cover') is not null then
    raise exception 'Removed cover still readable';
  end if;
  reset role;
  delete from public.connections where encounter_id = encounter;
  delete from auth.users where id = a;
  if exists(select 1 from public.profile_media where owner_id = a) then
    raise exception 'Image survived account deletion';
  end if;
end
$$;
rollback;
