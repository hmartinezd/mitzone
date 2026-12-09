begin;
do $$ begin
  if current_database() not like 'mitzone_test_%' or inet_server_addr() is not null then
    raise exception 'Disposable local Unix-socket test database required';
  end if;
end $$;

create function pg_temp.assert_true(value boolean,label text) returns void
language plpgsql as $$ begin
  if value is distinct from true then raise exception 'assertion failed: %',label; end if;
end $$;

create function pg_temp.assert_rejected(statement text, expected text) returns void
language plpgsql as $$
declare message text;
begin
  begin execute statement;
  exception when others then get stacked diagnostics message=message_text;
  end;
  if message is distinct from expected then
    raise exception 'expected %, got %',expected,coalesce(message,'success');
  end if;
end $$;

insert into auth.users(id) values
 ('00000000-0000-0000-0000-000000003601'),
 ('00000000-0000-0000-0000-000000003602'),
 ('00000000-0000-0000-0000-000000003603');
insert into public.profiles(id,display_name) values
 ('00000000-0000-0000-0000-000000003601','Direct sender'),
 ('00000000-0000-0000-0000-000000003602','Direct recipient'),
 ('00000000-0000-0000-0000-000000003603','Encounter fixture');

-- An existing derived encounter fixture tests recipients and eligibility.
-- No matcher invocation or presence mutation is needed.
insert into public.encounters(id,user_a,user_b,context_id,overlap_start,overlap_end) values
 ('00000000-0000-0000-0000-000000003611','00000000-0000-0000-0000-000000003602',
  '00000000-0000-0000-0000-000000003603','fixture:notification',now()-interval '6 minutes',now()-interval '1 minute'),
 ('00000000-0000-0000-0000-000000003612','00000000-0000-0000-0000-000000003602',
  '00000000-0000-0000-0000-000000003603','fixture:expired',now()-interval '8 days 5 minutes',now()-interval '8 days');

select pg_temp.assert_true(not has_table_privilege('authenticated','public.friend_handles','SELECT')
  and not has_table_privilege('authenticated','public.friend_handles','TRUNCATE')
  and not has_function_privilege('anon','public.find_friend(text,uuid)','EXECUTE')
  and not has_function_privilege('authenticated','public.claim_nearby_push(text,uuid)','EXECUTE'),
  'handle lookups are authenticated and raw table access is denied');

set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000003602',true);
select public.set_friend_handle('friend_fixture',false);
select set_config('mitzone_test.share_token',(select share_token::text from public.my_friend_handle()),true);
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000003601',true);
select pg_temp.assert_true((select count(*)=0 from public.find_friend('friend_fixture')),
  'search is opt-in');
select pg_temp.assert_true((select count(*)=0 from public.find_friend(
  p_share_token=>current_setting('mitzone_test.share_token')::uuid)), 'share link is opt-in');

select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000003602',true);
select public.set_friend_handle('friend_fixture',true);
select pg_temp.assert_rejected($q$select public.send_direct_connection_request('friend_fixture')$q$,
  'profile unavailable');
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000003601',true);
select public.set_friend_handle('sender_fixture',true);
select pg_temp.assert_true((select display_name='Direct recipient' from public.find_friend('FRIEND_FIXTURE')),
  'exact case-normalized lookup returns public name');
select pg_temp.assert_true((select count(*)=1 from public.find_friend(
  p_share_token=>current_setting('mitzone_test.share_token')::uuid)), 'share token resolves');
select public.send_direct_connection_request('friend_fixture');
select pg_temp.assert_rejected($q$select public.send_direct_connection_request('friend_fixture')$q$,
  'request already pending');
select pg_temp.assert_true((select count(*)=0 from public.list_connections()), 'sending is not mutual consent');
select pg_temp.assert_true((select count(*)=0 from public.notifications), 'sender cannot read recipient alerts');
select set_config('mitzone_test.request',(select id::text from public.list_connection_requests(false)),true);
select pg_temp.assert_rejected($q$select public.accept_connection_request(current_setting('mitzone_test.request')::uuid)$q$,
  'request unavailable');
select pg_temp.assert_true(public.direct_request_sender(current_setting('mitzone_test.request')::uuid) is null,
  'sender lookup does not bypass recipient ownership');

select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000003602',true);
select pg_temp.assert_rejected($q$select public.send_direct_connection_request('sender_fixture')$q$,
  'request already pending');
select pg_temp.assert_true(public.direct_request_sender(current_setting('mitzone_test.request')::uuid)='Direct sender',
  'recipient can identify a direct request');
select pg_temp.assert_true((select count(*)=2 from public.get_unread_nearby_notifications()),
  'eligible encounter and request counted separately, expired encounter hidden');
select set_config('mitzone_test.encounter_alert',(select id::text from public.get_unread_nearby_notifications() where type='encounter'),true);
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000003603',true);
select pg_temp.assert_true(not public.claim_nearby_notification(current_setting('mitzone_test.encounter_alert')::uuid,'encounter'),
  'the other participant cannot claim the recipient’s row');
select public.review_nearby_notifications(array[current_setting('mitzone_test.encounter_alert')::uuid],'encounter');
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000003602',true);
select pg_temp.assert_true(public.claim_nearby_notification(current_setting('mitzone_test.encounter_alert')::uuid,'encounter'),
  'first foreground alert claims its row');
select pg_temp.assert_true(not public.claim_nearby_notification(current_setting('mitzone_test.encounter_alert')::uuid,'encounter'),
  'second foreground alert is denied even while unread');
select public.review_nearby_notifications(array[current_setting('mitzone_test.encounter_alert')::uuid],'encounter');
select pg_temp.assert_true((select count(*)=1 and bool_and(type='connectionRequest')
  from public.get_unread_nearby_notifications()), 'reviewing encounters leaves requests unread');

select public.accept_connection_request(current_setting('mitzone_test.request')::uuid);
select pg_temp.assert_true((select count(*)=1 and bool_and(encounter_id is null and context_id is null)
  from public.list_connections()), 'accepted direct connection has no geographic context');
select pg_temp.assert_true((select count(*)=0 from public.connections)
  and (select count(*)=0 from public.connection_requests), 'legacy table feeds exclude direct records');
select public.get_or_create_conversation((select id from public.list_connections()));
select pg_temp.assert_true((select count(*)=1 from public.encounters),
  'direct connection does not create an encounter');
select pg_temp.assert_true((select count(*)=0 from public.get_unread_nearby_notifications()),
  'accepted requests leave the unread count');

insert into public.blocks(blocker_user_id,blocked_user_id)
  values(auth.uid(),'00000000-0000-0000-0000-000000003601');
select pg_temp.assert_true((select count(*)=0 from public.list_connections()),
  'blocking invalidates direct messaging access');
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000003601',true);
select pg_temp.assert_true((select count(*)=0 from public.find_friend('friend_fixture')),
  'blocked user cannot find the other account');
select pg_temp.assert_rejected($q$select public.send_direct_connection_request('friend_fixture')$q$,
  'profile unavailable');

select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000003603',true);
select public.send_direct_connection_request('friend_fixture');
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000003602',true);
select set_config('mitzone_test.push_request',(select id::text from public.get_unread_nearby_notifications()
  where type='connectionRequest'),true);
reset role;
select set_config('mitzone_test.push_encounter',(select id::text from public.encounter_alerts
  where encounter_id='00000000-0000-0000-0000-000000003611'
    and recipient_user_id='00000000-0000-0000-0000-000000003603'),true);
select set_config('mitzone_test.push_expired',(select id::text from public.encounter_alerts
  where encounter_id='00000000-0000-0000-0000-000000003612'
    and recipient_user_id='00000000-0000-0000-0000-000000003603'),true);
set local role service_role;
select pg_temp.assert_true((select count(*)=1 from public.claim_nearby_push('notifications',
  current_setting('mitzone_test.push_request')::uuid)), 'eligible direct request can be pushed');
select pg_temp.assert_true((select count(*)=0 from public.claim_nearby_push('notifications',
  current_setting('mitzone_test.push_request')::uuid)), 'direct request push is claimed once');
select pg_temp.assert_true((select count(*)=1 from public.claim_nearby_push('encounter_alerts',
  current_setting('mitzone_test.push_encounter')::uuid)), 'eligible encounter can be pushed');
select pg_temp.assert_true((select count(*)=0 from public.claim_nearby_push('encounter_alerts',
  current_setting('mitzone_test.push_expired')::uuid)), 'expired encounter cannot be pushed');
set local role authenticated;
select public.decline_connection_request((select id from public.list_connection_requests(true) where status='pending'));
select pg_temp.assert_true((select count(*)=0 from public.list_connections()),
  'declining a direct request does not create a connection');
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000003603',true);
select pg_temp.assert_rejected($q$select public.send_direct_connection_request('friend_fixture')$q$,
  'request limit reached');
insert into public.blocks(blocker_user_id,blocked_user_id)
  values(auth.uid(),'00000000-0000-0000-0000-000000003602');
select pg_temp.assert_true((select count(*)=0 from public.get_unread_nearby_notifications() where type='encounter'),
  'blocked encounter alerts are hidden immediately');

reset role;
delete from auth.users where id='00000000-0000-0000-0000-000000003601';
set constraints all immediate;
select pg_temp.assert_true((select count(*)=0 from public.friend_handles where username='sender_fixture')
  and (select count(*)=0 from public.connections where user_a_id='00000000-0000-0000-0000-000000003601')
  and (select count(*)=1 from public.friend_handles where username='friend_fixture'),
  'deleting a synthetic direct sender removes their handle and connection while preserving the peer handle');
rollback;
