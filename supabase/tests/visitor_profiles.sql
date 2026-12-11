begin;
do $$ begin
  if current_database() not like 'mitzone_test_%' or inet_server_addr() is not null then
    raise exception 'Disposable local Unix-socket test database required';
  end if;
end $$;
create function pg_temp.check_access(ok boolean, label text) returns void
language plpgsql as $$ begin
  if ok is distinct from true then raise exception 'Visitor access failed: %', label; end if;
end $$;

insert into auth.users(id) values
 ('38000000-0000-0000-0000-000000000001'),
 ('38000000-0000-0000-0000-000000000002'),
 ('38000000-0000-0000-0000-000000000003');
insert into public.profiles(id,display_name,avatar_uri,bio,city,interests) values
 ('38000000-0000-0000-0000-000000000001','Viewer',null,null,null,'["Hiking","Private hobby"]'),
 ('38000000-0000-0000-0000-000000000002','Target','mitzone:avatar','Biography','City','["hiking","Music"]'),
 ('38000000-0000-0000-0000-000000000003','Stranger',null,null,null,'[]');
insert into public.profile_media(owner_id,kind,png) values
 ('38000000-0000-0000-0000-000000000002','avatar',decode(repeat('00',45),'hex')),
 ('38000000-0000-0000-0000-000000000002','cover',decode(repeat('00',45),'hex'));

select pg_temp.check_access(not has_function_privilege('anon','public.get_visitor_profile(uuid,text)','execute')
 and not has_function_privilege('anon','public.read_visitor_media(uuid,text,text)','execute')
 and not has_table_privilege('authenticated','public.profile_media','select'), 'anonymous and raw media denied');
set local role authenticated;
select set_config('request.jwt.claim.sub','38000000-0000-0000-0000-000000000002',true);
select public.set_friend_handle('visitor_fixture',true);
select set_config('request.jwt.claim.sub','38000000-0000-0000-0000-000000000001',true);
select pg_temp.check_access(public.get_visitor_profile('38000000-0000-0000-0000-000000000002') is null
 and public.get_visitor_profile(p_username=>'visitor_fixture')->>'display_name'='Target'
 and public.get_visitor_profile(p_username=>'visitor_fixture')->>'bio' is null
 and public.read_visitor_media(null,'visitor_fixture','avatar') is null, 'no enumeration or legacy discoverability expansion');

select set_config('request.jwt.claim.sub','38000000-0000-0000-0000-000000000002',true);
insert into public.profile_visibility(owner_id,avatar,cover,bio,city,interests)
values(auth.uid(),'discoverable','connections','discoverable','private','discoverable');
select set_config('request.jwt.claim.sub','38000000-0000-0000-0000-000000000001',true);
select pg_temp.check_access(public.get_visitor_profile(p_username=>'visitor_fixture')->>'bio'='Biography'
 and public.get_visitor_profile(p_username=>'visitor_fixture')->>'city' is null
 and public.get_visitor_profile(p_username=>'visitor_fixture')->'common_interests'='["hiking"]'
 and public.read_visitor_media(null,'visitor_fixture','avatar') is not null
 and public.read_visitor_media(null,'visitor_fixture','cover') is null
 and not exists (select 1 from public.profile_visibility), 'field preferences, common interests, media and owner RLS');

select public.send_direct_connection_request('visitor_fixture');
select pg_temp.check_access(public.get_visitor_profile('38000000-0000-0000-0000-000000000002')->>'pending'='true'
 and public.get_visitor_profile('38000000-0000-0000-0000-000000000002')->>'connection_id' is null,
 'pending provides a profile but no messaging relationship');
select set_config('request.jwt.claim.sub','38000000-0000-0000-0000-000000000002',true);
select public.accept_connection_request((public.get_visitor_profile('38000000-0000-0000-0000-000000000001')->>'incoming_id')::uuid);
select public.set_friend_handle('visitor_fixture',false);
select set_config('request.jwt.claim.sub','38000000-0000-0000-0000-000000000001',true);
select pg_temp.check_access(public.get_visitor_profile(p_username=>'visitor_fixture') is null
 and public.get_visitor_profile('38000000-0000-0000-0000-000000000002')->>'connection_id' is not null
 and public.read_visitor_media('38000000-0000-0000-0000-000000000002',null,'cover') is not null, 'only authorized connection retains access after opting out of lookup');
select set_config('request.jwt.claim.sub','38000000-0000-0000-0000-000000000002',true);
update public.profile_visibility set avatar='private',interests='private' where owner_id=auth.uid();
select set_config('request.jwt.claim.sub','38000000-0000-0000-0000-000000000001',true);
select pg_temp.check_access(public.get_visitor_profile('38000000-0000-0000-0000-000000000002')->>'common_interests' is null
 and public.read_profile_media('38000000-0000-0000-0000-000000000002','avatar') is null
 and public.read_visitor_media('38000000-0000-0000-0000-000000000002',null,'avatar') is null, 'legacy media and visitor media both redact after privacy changes');
reset role;
insert into public.blocks(blocker_user_id,blocked_user_id) values
 ('38000000-0000-0000-0000-000000000002','38000000-0000-0000-0000-000000000001');
set local role authenticated;
select pg_temp.check_access(public.get_visitor_profile('38000000-0000-0000-0000-000000000002') is null
 and public.read_visitor_media('38000000-0000-0000-0000-000000000002',null,'cover') is null, 'incoming block denies profile and media');
select set_config('request.jwt.claim.sub','38000000-0000-0000-0000-000000000002',true);
select pg_temp.check_access(public.get_visitor_profile('38000000-0000-0000-0000-000000000001') is null
 and public.read_profile_media(auth.uid(),'avatar') is not null, 'outgoing block denies profile and preserves owner media');
rollback;
