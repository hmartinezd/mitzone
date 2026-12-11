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
create function pg_temp.reject_save(owner_id uuid, lease_id uuid, cell text) returns void
language plpgsql as $$ begin
  begin
    perform public.save_confirmed_moment(owner_id,lease_id,cell,'place','fixture_place');
  exception when raise_exception then
    if sqlerrm = 'Presence is unavailable' then return; end if;
    raise;
  end;
  raise exception 'Unexpectedly saved without eligible presence';
end $$;

insert into auth.users(id) values
 ('40000000-0000-0000-0000-000000000001'),
 ('40000000-0000-0000-0000-000000000002');
insert into public.device_tokens(user_id,token,platform) values
 ('40000000-0000-0000-0000-000000000001','owner-fixture-token','android'),
 ('40000000-0000-0000-0000-000000000002','other-fixture-token','android');
select pg_temp.check_result(
  not has_function_privilege('authenticated','public.save_confirmed_moment(uuid,uuid,text,text,text,text,text)','execute')
  and not has_function_privilege('anon','public.save_confirmed_moment(uuid,uuid,text,text,text,text,text)','execute')
  and not has_column_privilege('authenticated','public.moments','visit_key','select')
  and not has_table_privilege('authenticated','public.moments','insert'),
  'clients cannot fabricate Moments or read deduplication values');

set local role authenticated;
select set_config('request.jwt.claim.sub','40000000-0000-0000-0000-000000000001',true);
select set_config('test.moment_lease', e.evidence_id::text, true)
from public.record_foreground_presence(40.71,-74) e;
select pg_temp.check_result((select count(id)=0 from public.moments), 'activation alone saves nothing');
set local role service_role;
select set_config('test.saved_moment',public.save_confirmed_moment(
  '40000000-0000-0000-0000-000000000001',current_setting('test.moment_lease')::uuid,
  'cell:4071:-7400','place','fixture_place')::text,true);
select pg_temp.check_result(public.save_confirmed_moment(
  '40000000-0000-0000-0000-000000000001',current_setting('test.moment_lease')::uuid,
  'cell:4071:-7400','place','fixture_place')::text=current_setting('test.saved_moment'),
  'same experience and lease returns the existing ID');
select public.save_confirmed_moment(
  '40000000-0000-0000-0000-000000000001',current_setting('test.moment_lease')::uuid,
  'cell:4071:-7400','event','fixture_event','My event nickname','My private note');
select pg_temp.reject_save('40000000-0000-0000-0000-000000000001',current_setting('test.moment_lease')::uuid,'cell:4000:-7400');
select pg_temp.reject_save('40000000-0000-0000-0000-000000000002',current_setting('test.moment_lease')::uuid,'cell:4071:-7400');

set local role authenticated;
select set_config('request.jwt.claim.sub','40000000-0000-0000-0000-000000000002',true);
delete from public.moments where id=current_setting('test.saved_moment')::uuid;
update public.moments set personal_title='Other account' where id=current_setting('test.saved_moment')::uuid;
select pg_temp.check_result((select count(id)=0 from public.moments), 'other accounts cannot list or delete');
select set_config('request.jwt.claim.sub','40000000-0000-0000-0000-000000000001',true);
select pg_temp.check_result((select count(id)=2 from public.moments), 'solo saves succeed and remain private');
select pg_temp.check_result((select google_place_id is null from public.moments where kind='event'),
  'event identifier is not stored');
select pg_temp.check_result((select personal_title='My event nickname' and personal_description='My private note'
  from public.moments where kind='event'),'only author-entered notes saved for event');
update public.moments set personal_title='Changed nickname',personal_description=null where kind='event';
select pg_temp.check_result((select personal_title='Changed nickname' and personal_description is null
  and verification='presence_confirmed_nearby' from public.moments where kind='event'),
  'owner can edit and clear notes; verification remains independent');
select pg_temp.check_result(not has_column_privilege('authenticated','public.moments','verification','update')
  and not has_column_privilege('authenticated','public.moments','google_place_id','update'),
  'verification and provider metadata cannot be edited by clients');
delete from public.moments where id=current_setting('test.saved_moment')::uuid;
select pg_temp.check_result((select count(id)=1 from public.moments), 'owner can delete');
reset role;
update public.presence_evidence set observed_end=now()-interval '100 seconds',
  observed_start=now()-interval '101 seconds' where id=current_setting('test.moment_lease')::uuid;
set local role service_role;
select pg_temp.reject_save('40000000-0000-0000-0000-000000000001',current_setting('test.moment_lease')::uuid,'cell:4071:-7400');
reset role;
update public.presence_evidence set expires_at=now()-interval '1 second',
  observed_end=now()-interval '2 seconds', observed_start=now()-interval '3 seconds'
  where id=current_setting('test.moment_lease')::uuid;
set local role service_role;
select pg_temp.reject_save('40000000-0000-0000-0000-000000000001',current_setting('test.moment_lease')::uuid,'cell:4071:-7400');
set local role authenticated;
select public.stop_foreground_presence();
select pg_temp.check_result((select count(id)=1 from public.moments), 'Stop preserves saved Moment');
set local role service_role;
select pg_temp.reject_save('40000000-0000-0000-0000-000000000001',current_setting('test.moment_lease')::uuid,'cell:4071:-7400');
reset role;
delete from auth.users where id='40000000-0000-0000-0000-000000000001';
select pg_temp.check_result(not exists(select 1 from public.moments), 'account deletion cascades');
select pg_temp.check_result(not exists(select 1 from public.device_tokens where token='owner-fixture-token')
  and exists(select 1 from public.device_tokens where token='other-fixture-token'),
  'account deletion removes only the deleted owner’s push token');
rollback;
