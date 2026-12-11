begin;
do $$ begin
  if current_database() not like 'mitzone_test_%' or inet_server_addr() is not null then
    raise exception 'Disposable local Unix-socket test database required';
  end if;
end $$;
create function pg_temp.check_result(ok boolean,label text) returns void
language plpgsql as $$ begin
  if ok is distinct from true then raise exception 'Assertion failed: %',label; end if;
end $$;
create function pg_temp.reject(statement text,expected text) returns void
language plpgsql as $$ begin
  execute statement;
  raise exception 'unexpected success';
exception when others then
  if sqlerrm<>expected then raise; end if;
end $$;

insert into auth.users(id) values
 ('41000000-0000-0000-0000-000000000001'), ('41000000-0000-0000-0000-000000000002');
insert into public.moments(id,owner_id,kind,visit_key,saved_on,personal_title) values
 ('41000000-0000-0000-0000-000000000021','41000000-0000-0000-0000-000000000001','event',sha256('a'::bytea),current_date-30,'Old Moment'),
 ('41000000-0000-0000-0000-000000000022','41000000-0000-0000-0000-000000000001','event',sha256('b'::bytea),current_date-30,null),
 ('41000000-0000-0000-0000-000000000023','41000000-0000-0000-0000-000000000002','event',sha256('c'::bytea),current_date-30,null);

select set_config('test.png','iVBORw0KGgoAAAANSUhEUgAAAAIAAAABCAIAAAB7QOjdAAAAD0lEQVR4nGMwT2q5st4cAAlcAthBBiX6AAAAAElFTkSuQmCC',true);
select set_config('test.metadata_png','iVBORw0KGgoAAAANSUhEUgAAAAIAAAABCAIAAAB7QOjdAAAAFGVYSWZHUFMgbWV0YWRhdGEgZml4dHVyZbJ6rx0AAAAPSURBVHicYzBParmy3hwACVwC2EEGJfoAAAAASUVORK5CYII=',true);
select pg_temp.check_result(not has_table_privilege('authenticated','public.moment_photos','select')
  and not has_function_privilege('anon','public.list_moment_photos(uuid)','execute')
  and not has_function_privilege('authenticated','public.resolve_moment_photo(uuid,uuid)','execute'),
  'clients cannot read object paths or private tables');

set local role service_role;
do $$
declare
  owner uuid := '41000000-0000-0000-0000-000000000001';
  outsider uuid := '41000000-0000-0000-0000-000000000002';
  m uuid := '41000000-0000-0000-0000-000000000021';
  second_m uuid := '41000000-0000-0000-0000-000000000022';
  png text := current_setting('test.png');
  first_revision uuid;
  pending uuid;
begin
  for i in 1..9 loop
    pending := public.reserve_moment_photo(owner,m,null,png,png);
    if i=1 then first_revision := pending; end if;
    perform public.finish_moment_photo(owner,pending);
  end loop;
  pending := public.reserve_moment_photo(owner,m,null,png,png);
  perform pg_temp.reject(format('select public.reserve_moment_photo(%L,%L,null,%L,%L)',owner,m,png,png),
    'This Moment already has 10 photos or reservations');
  perform public.finish_moment_photo(owner,pending);

  perform pg_temp.reject(format('select public.reserve_moment_photo(%L,%L,null,%L,%L)',outsider,m,png,png),'Moment unavailable');
  perform pg_temp.reject(format('select public.reserve_moment_photo(%L,%L,null,%L,%L)',owner,second_m,current_setting('test.metadata_png'),png),'Invalid photo');
  perform pg_temp.reject(format('select public.reserve_moment_photo(%L,%L,null,repeat(''A'',1048577),%L)',owner,second_m,png),'Invalid photo');
  perform set_config('test.first_revision',first_revision::text,true);
end
$$;

set local role authenticated;
select set_config('request.jwt.claim.sub','41000000-0000-0000-0000-000000000001',true);
select set_config('test.first_id',(select id::text from public.list_moment_photos('41000000-0000-0000-0000-000000000021') limit 1),true);
select set_config('test.second_id',(select id::text from public.list_moment_photos('41000000-0000-0000-0000-000000000021') offset 1 limit 1),true);
select pg_temp.check_result((select count=10 from public.moment_photo_summaries(array['41000000-0000-0000-0000-000000000021']::uuid[])), 'ten published');
select set_config('request.jwt.claim.sub','41000000-0000-0000-0000-000000000002',true);
select pg_temp.check_result(not exists(select 1 from public.list_moment_photos('41000000-0000-0000-0000-000000000021'))
  and not exists(select 1 from public.moment_photo_summaries(array['41000000-0000-0000-0000-000000000021']::uuid[])), 'outsider sees no metadata');

set local role service_role;
do $$
declare
  owner uuid := '41000000-0000-0000-0000-000000000001';
  outsider uuid := '41000000-0000-0000-0000-000000000002';
  m uuid := '41000000-0000-0000-0000-000000000021';
  another uuid := '41000000-0000-0000-0000-000000000022';
  image uuid := current_setting('test.first_id');
  second uuid := current_setting('test.second_id');
  old uuid := current_setting('test.first_revision');
  png text := current_setting('test.png');
  attempt uuid;
begin
  perform pg_temp.check_result(public.resolve_moment_photo(owner,image)=old
    and public.resolve_moment_photo(outsider,image) is null, 'owner-only resolution');
  attempt := public.reserve_moment_photo(owner,m,image,png,png);
  perform public.abandon_moment_photo(owner,attempt);
  perform pg_temp.check_result(public.resolve_moment_photo(owner,image)=old, 'failed replacement preserves original');
  perform pg_temp.reject(format('select public.finish_moment_photo(%L,%L)',owner,attempt),'Upload unavailable');

  attempt := public.reserve_moment_photo(owner,m,image,png,png);
  perform public.finish_moment_photo(owner,attempt);
  perform pg_temp.check_result(public.resolve_moment_photo(owner,image)=attempt, 'published replacement changes revision');
  perform public.change_moment_photos(owner,m,'move',second,-1);
  perform public.change_moment_photos(owner,m,'cover',image,null);
  perform set_config('test.replacement',attempt::text,true);
  perform set_config('test.inflight',public.reserve_moment_photo(owner,another,null,png,png)::text,true);
end
$$;

set local role authenticated;
select set_config('request.jwt.claim.sub','41000000-0000-0000-0000-000000000001',true);
select pg_temp.check_result((select id::text=current_setting('test.second_id') from public.list_moment_photos('41000000-0000-0000-0000-000000000021') limit 1),
  'swipe order changes independently');
select pg_temp.check_result((select id::text=current_setting('test.first_id') from public.list_moment_photos('41000000-0000-0000-0000-000000000021') where is_cover), 'cover selection survives order');
select pg_temp.check_result((select verification='presence_confirmed_nearby' and personal_title='Old Moment'
  from public.moments where id='41000000-0000-0000-0000-000000000021'), 'photo edits preserve notes and verification');
delete from public.moments where id='41000000-0000-0000-0000-000000000022';
set local role service_role;
select pg_temp.reject(format('select public.finish_moment_photo(%L,%L)','41000000-0000-0000-0000-000000000001',current_setting('test.inflight')),'Upload unavailable');

-- Simulate two Storage metadata rows that the remover may fail to clear.
reset role;
insert into storage.objects(bucket_id,name,created_at) values
 ('moment-photos',current_setting('test.first_revision')||'/full.png',now()),
 ('moment-photos','41000000-0000-0000-0000-000000000091/full.png',now()-interval '2 hours'),
 ('moment-photos','41000000-0000-0000-0000-000000000092/full.png',now());
set local role service_role;
select count(*) from public.claim_moment_photo_cleanup();
select pg_temp.check_result(not public.finish_moment_photo_cleanup(current_setting('test.first_revision')::uuid,1), 'failed removal remains queued');
reset role;
select pg_temp.check_result(exists(select 1 from public.moment_photo_jobs where revision='41000000-0000-0000-0000-000000000091' and state='cleanup')
  and not exists(select 1 from public.moment_photo_jobs where revision='41000000-0000-0000-0000-000000000092'),
  'reconciliation picks old orphans and avoids recent writes');
-- Deletion here simulates the Storage API in the disposable catalog fixture.
delete from storage.objects where name=current_setting('test.first_revision')||'/full.png';
set local role service_role;
select pg_temp.check_result(public.finish_moment_photo_cleanup(current_setting('test.first_revision')::uuid,1),
  'retry acknowledgement only clears a missing object');
select set_config('test.account_inflight',public.reserve_moment_photo(
  '41000000-0000-0000-0000-000000000001','41000000-0000-0000-0000-000000000021',
  current_setting('test.second_id')::uuid,current_setting('test.png'),current_setting('test.png'))::text,true);
select public.begin_moment_photo_account_deletion('41000000-0000-0000-0000-000000000001');
select pg_temp.check_result(public.resolve_moment_photo('41000000-0000-0000-0000-000000000001',current_setting('test.first_id')::uuid) is null,
  'account deletion immediately revokes read');
select pg_temp.reject(format('select public.finish_moment_photo(%L,%L)','41000000-0000-0000-0000-000000000001',current_setting('test.account_inflight')),'Upload unavailable');
reset role;
delete from auth.users where id='41000000-0000-0000-0000-000000000001';
set constraints all immediate;
select pg_temp.check_result(not exists(select 1 from public.moment_photos)
  and exists(select 1 from public.moment_photo_jobs where revision=current_setting('test.replacement')::uuid and state='cleanup')
  and exists(select 1 from public.moment_photo_jobs where revision=current_setting('test.account_inflight')::uuid and state='cleanup' and owner_id is null)
  and exists(select 1 from public.moments where id='41000000-0000-0000-0000-000000000023'),
  'account cascade preserves outstanding cleanup and other accounts');
rollback;
