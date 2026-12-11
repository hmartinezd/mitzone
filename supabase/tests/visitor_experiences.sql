begin;
do $$ begin
  if current_database() not like 'mitzone_test_%' or inet_server_addr() is not null then
    raise exception 'Disposable local Unix-socket test database required';
  end if;
end $$;

create function pg_temp.check_result(ok boolean,label text) returns void language plpgsql as $$
begin
  if ok is distinct from true then raise exception 'Assertion failed: %',label; end if;
end
$$;

-- O is the owner, F an active friend, P a pending request, E an
-- actionable Shared Moment peer, X an expired one, and S a stranger.
insert into auth.users(id)
select ('42000000-0000-0000-0000-00000000000'||n)::uuid from generate_series(1,6) n;
insert into public.profiles(id,display_name)
select id,'Fixture '||right(id::text,1) from auth.users where id::text like '42000000-%';
insert into public.friend_handles(user_id,username,discoverable) values
 ('42000000-0000-0000-0000-000000000001','experience_owner',true),
 ('42000000-0000-0000-0000-000000000002','experience_friend',true);
insert into public.connections(id,user_a_id,user_b_id) values
 ('42000000-0000-0000-0000-000000000011','42000000-0000-0000-0000-000000000001','42000000-0000-0000-0000-000000000002');
insert into public.connection_requests(id,sender_user_id,recipient_user_id)
values('42000000-0000-0000-0000-000000000012','42000000-0000-0000-0000-000000000003','42000000-0000-0000-0000-000000000001');
insert into public.encounters(id,user_a,user_b,context_id,overlap_start,overlap_end) values
 ('42000000-0000-0000-0000-000000000013','42000000-0000-0000-0000-000000000001',
  '42000000-0000-0000-0000-000000000004','fixture:active',now()-interval '7 minutes',now()-interval '1 minute'),
 ('42000000-0000-0000-0000-000000000014','42000000-0000-0000-0000-000000000001',
  '42000000-0000-0000-0000-000000000005','fixture:expired',now()-interval '8 days 6 minutes',now()-interval '8 days');

insert into public.moments(id,owner_id,kind,visit_key,saved_on,personal_title,personal_description,google_place_id) values
 ('42000000-0000-0000-0000-000000000021','42000000-0000-0000-0000-000000000001','event',sha256('a'::bytea),current_date,'Private title','Private note',null),
 ('42000000-0000-0000-0000-000000000022','42000000-0000-0000-0000-000000000001','event',sha256('b'::bytea),current_date,'Friends title','Friends note',null),
 ('42000000-0000-0000-0000-000000000023','42000000-0000-0000-0000-000000000001','place',sha256('c'::bytea),current_date,'Visible title','Visible note','private_provider_fixture')
 on conflict do nothing;
insert into public.moment_photos(id,moment_id,position,revision)
select ('42000000-0000-0000-0000-00000000003'||n)::uuid,
       ('42000000-0000-0000-0000-00000000002'||n)::uuid,0,
       ('42000000-0000-0000-0000-00000000004'||n)::uuid from generate_series(1,3) n;
insert into public.moment_photos(id,moment_id,position,revision)
values ('42000000-0000-0000-0000-000000000034','42000000-0000-0000-0000-000000000021',1,
  '42000000-0000-0000-0000-000000000044');

select pg_temp.check_result(not has_function_privilege('anon','public.list_visitor_experiences(uuid,text,integer)','execute')
 and not has_function_privilege('anon','public.list_visitor_experience_photos(uuid,uuid,text)','execute')
 and not has_function_privilege('anon','public.resolve_visitor_experience_photo(uuid,uuid,text)','execute')
 and not has_column_privilege('authenticated','public.moments','verification','update'),
 'anonymous readers and verification writes are denied');

set local role authenticated;
select set_config('request.jwt.claim.sub','42000000-0000-0000-0000-000000000001',true);
select pg_temp.check_result((select count(id)=3 and bool_and(visibility='only_me') from public.moments),
  'new Moments default to Only me and owner can read all');
select pg_temp.check_result((select count(*)=2 from public.list_moment_photos('42000000-0000-0000-0000-000000000021')),
  'owner retains access to private photos');
update public.moments set visibility='only_friends' where id='42000000-0000-0000-0000-000000000022';
update public.moments set visibility='all_users' where id='42000000-0000-0000-0000-000000000023';

create function pg_temp.expect_experiences(viewer uuid,peer uuid,username text,friends boolean,everyone boolean)
returns void language plpgsql as $$
declare
  results jsonb;
  count_public integer;
begin
  perform set_config('request.jwt.claim.sub',viewer::text,true);
  select coalesce(jsonb_agg(to_jsonb(v)),'[]'::jsonb),count(*) into results,count_public
    from public.list_visitor_experiences(peer,username) v;
  perform pg_temp.check_result(count_public=(friends::int+everyone::int),'only authorized rows contribute to count');
  perform pg_temp.check_result(not (results::text like '%Private title%' or results::text like '%Private note%'
      or results::text like '%private_provider_fixture%' or results::text like '%google_place_id%'),
    'private text and provider IDs do not leak');
  perform pg_temp.check_result(not exists(
    select 1 from public.list_visitor_experience_photos('42000000-0000-0000-0000-000000000021',peer,username)
  ) and public.resolve_visitor_experience_photo('42000000-0000-0000-0000-000000000031',peer,username) is null,
    'private gallery and direct photo resolver both deny');
  perform pg_temp.check_result((exists(
    select 1 from public.list_visitor_experience_photos('42000000-0000-0000-0000-000000000022',peer,username)
  ))=friends and
  (public.resolve_visitor_experience_photo('42000000-0000-0000-0000-000000000032',peer,username) is not null)=friends,
    'friend gallery and resolver enforce the same rule');
  perform pg_temp.check_result((exists(
    select 1 from public.list_visitor_experience_photos('42000000-0000-0000-0000-000000000023',peer,username)
  ))=everyone and
  (public.resolve_visitor_experience_photo('42000000-0000-0000-0000-000000000033',peer,username) is not null)=everyone,
    'All users gallery and resolver enforce profile access');
  perform pg_temp.check_result(not exists(
    select 1 from public.list_visitor_experiences(peer,username) where photo_count<>1
  ),'private photos do not contribute to visible photo counts');
end $$;
select pg_temp.expect_experiences('42000000-0000-0000-0000-000000000002','42000000-0000-0000-0000-000000000001',null,true,true);
select pg_temp.expect_experiences('42000000-0000-0000-0000-000000000003','42000000-0000-0000-0000-000000000001',null,false,true);
select pg_temp.expect_experiences('42000000-0000-0000-0000-000000000004','42000000-0000-0000-0000-000000000001',null,false,true);
select pg_temp.expect_experiences('42000000-0000-0000-0000-000000000005','42000000-0000-0000-0000-000000000001',null,false,false);
select pg_temp.expect_experiences('42000000-0000-0000-0000-000000000006','42000000-0000-0000-0000-000000000001',null,false,false);
select pg_temp.expect_experiences('42000000-0000-0000-0000-000000000006',null,'experience_owner',false,true);
select pg_temp.expect_experiences('42000000-0000-0000-0000-000000000006',null,null,false,false);
select pg_temp.expect_experiences('42000000-0000-0000-0000-000000000006','42000000-0000-0000-0000-000000000001','experience_owner',false,false);
select pg_temp.expect_experiences('42000000-0000-0000-0000-000000000006','42000000-0000-0000-0000-000000000002',null,false,false);

select pg_temp.check_result(public.get_visitor_profile(null,'experience_friend') is not null
  and public.resolve_visitor_experience_photo('42000000-0000-0000-0000-000000000033',null,'experience_friend') is null,
  'a valid different profile cannot unlock a borrowed photo ID');

update public.moments set visibility='all_users',personal_title='Visitor write' where id='42000000-0000-0000-0000-000000000021';
delete from public.moments where id='42000000-0000-0000-0000-000000000023';
select pg_temp.check_result(not exists(select id from public.moments),'visitor cannot read or mutate owner table');
select set_config('request.jwt.claim.sub','42000000-0000-0000-0000-000000000001',true);
select pg_temp.check_result((select visibility='only_me' and personal_title='Private title' from public.moments
 where id='42000000-0000-0000-0000-000000000021'),'visitor edit left private data intact');
update public.moments set visibility='only_me' where id='42000000-0000-0000-0000-000000000023';
select pg_temp.expect_experiences('42000000-0000-0000-0000-000000000006',null,'experience_owner',false,false);
select set_config('request.jwt.claim.sub','42000000-0000-0000-0000-000000000001',true);
update public.moments set visibility='all_users' where id='42000000-0000-0000-0000-000000000023';
select public.set_friend_handle('experience_owner',false);
select pg_temp.expect_experiences('42000000-0000-0000-0000-000000000006',null,'experience_owner',false,false);
select pg_temp.expect_experiences('42000000-0000-0000-0000-000000000002','42000000-0000-0000-0000-000000000001',null,true,true);
select public.remove_connection('42000000-0000-0000-0000-000000000011');
select pg_temp.expect_experiences('42000000-0000-0000-0000-000000000002','42000000-0000-0000-0000-000000000001',null,false,false);

reset role;
update public.encounters set overlap_start=now()-interval '8 days 7 minutes',overlap_end=now()-interval '8 days'
where id='42000000-0000-0000-0000-000000000013';
update public.connection_requests set invalidated_at=now() where id='42000000-0000-0000-0000-000000000012';
set local role authenticated;
select pg_temp.expect_experiences('42000000-0000-0000-0000-000000000003','42000000-0000-0000-0000-000000000001',null,false,false);
select pg_temp.expect_experiences('42000000-0000-0000-0000-000000000004','42000000-0000-0000-0000-000000000001',null,false,false);
select set_config('request.jwt.claim.sub','42000000-0000-0000-0000-000000000001',true);
select public.set_friend_handle('experience_owner',true);
select pg_temp.expect_experiences('42000000-0000-0000-0000-000000000006',null,'experience_owner',false,true);
reset role;
insert into public.blocks(blocker_user_id,blocked_user_id) values
 ('42000000-0000-0000-0000-000000000001','42000000-0000-0000-0000-000000000006'),
 ('42000000-0000-0000-0000-000000000005','42000000-0000-0000-0000-000000000001');
set local role authenticated;
select pg_temp.expect_experiences('42000000-0000-0000-0000-000000000006',null,'experience_owner',false,false);
select pg_temp.expect_experiences('42000000-0000-0000-0000-000000000005',null,'experience_owner',false,false);
select pg_temp.expect_experiences('42000000-0000-0000-0000-000000000002',null,'experience_owner',false,true);

set local role service_role;
select public.begin_moment_photo_account_deletion('42000000-0000-0000-0000-000000000001');
set local role authenticated;
select pg_temp.expect_experiences('42000000-0000-0000-0000-000000000002',null,'experience_owner',false,false);
select set_config('request.jwt.claim.sub','42000000-0000-0000-0000-000000000001',true);
delete from public.moments where id='42000000-0000-0000-0000-000000000023';
reset role;
select pg_temp.check_result(exists(select 1 from public.moment_photo_jobs
  where revision='42000000-0000-0000-0000-000000000043' and state='cleanup'),'owner delete still queues media cleanup');
rollback;
