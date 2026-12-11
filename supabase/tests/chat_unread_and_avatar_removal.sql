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

insert into auth.users(id) values
 ('39000000-0000-0000-0000-000000000001'),
 ('39000000-0000-0000-0000-000000000002'),
 ('39000000-0000-0000-0000-000000000003');
insert into public.profiles(id,display_name,avatar_uri) values
 ('39000000-0000-0000-0000-000000000001','Sender', 'mitzone:avatar'),
 ('39000000-0000-0000-0000-000000000002','Receiver',null),
 ('39000000-0000-0000-0000-000000000003','Outsider',null);
insert into public.profile_media(owner_id,kind,png)
values('39000000-0000-0000-0000-000000000001','avatar',decode(repeat('00',45),'hex'));
insert into public.connections(id,user_a_id,user_b_id) values
 ('39000000-0000-0000-0000-000000000010','39000000-0000-0000-0000-000000000001','39000000-0000-0000-0000-000000000002');
select pg_temp.check_result(
  not has_function_privilege('anon','public.count_unread_chat_messages()','execute')
  and not has_function_privilege('authenticated','public.claim_message_push(uuid)','execute'),
  'RPC grants');
set local role authenticated;
select set_config('request.jwt.claim.sub','39000000-0000-0000-0000-000000000001',true);
select set_config('test.chat_id',(public.get_or_create_conversation('39000000-0000-0000-0000-000000000010')).id::text,true);
select set_config('test.message_id',(public.send_message(current_setting('test.chat_id')::uuid,'Fixture','client-key-one')).id::text,true);
select pg_temp.check_result((public.send_message(current_setting('test.chat_id')::uuid,'Fixture','client-key-one')).id::text
  =current_setting('test.message_id') and public.count_unread_chat_messages()=0,'send retry and sender badge');
select public.send_message(current_setting('test.chat_id')::uuid,'Second fixture','client-key-two');

select set_config('request.jwt.claim.sub','39000000-0000-0000-0000-000000000003',true);
select public.read_chat_messages(current_setting('test.chat_id')::uuid,array[current_setting('test.message_id')::uuid]);
select pg_temp.check_result(public.count_unread_chat_messages()=0,'outsider cannot read or acknowledge');
select set_config('request.jwt.claim.sub','39000000-0000-0000-0000-000000000002',true);
select pg_temp.check_result(public.count_unread_chat_messages()=2,'exact incoming count after duplicate send');
update public.notifications set read_at=now() where recipient_user_id=auth.uid();
select pg_temp.check_result(public.count_unread_chat_messages()=2,'notification list does not clear messages');
select public.read_chat_messages(current_setting('test.chat_id')::uuid,array[current_setting('test.message_id')::uuid]);
select pg_temp.check_result(public.count_unread_chat_messages()=1,'only supplied message marked read');
select set_config('test.push_id',(select id::text from public.notifications
  where recipient_user_id=auth.uid() and message_id is not null and message_read_at is null),true);

set local role service_role;
select pg_temp.check_result(public.claim_message_push(current_setting('test.push_id')::uuid),'first push claim');
select pg_temp.check_result(not public.claim_message_push(current_setting('test.push_id')::uuid),'repeat push claim rejected');
reset role;
insert into public.blocks(blocker_user_id,blocked_user_id)
values('39000000-0000-0000-0000-000000000001','39000000-0000-0000-0000-000000000002');
set local role authenticated;
select pg_temp.check_result(public.count_unread_chat_messages()=0,'remote block hides unread count');
select set_config('request.jwt.claim.sub','39000000-0000-0000-0000-000000000001',true);
select public.save_my_profile_with_avatar(jsonb_build_object('id',auth.uid(),'display_name','Sender',
  'languages','[]'::jsonb,'interests','[]'::jsonb),null);
select pg_temp.check_result(public.read_profile_media(auth.uid(),'avatar') is null
  and (select avatar_uri is null from public.profiles where id=auth.uid()),'atomic avatar removal');
rollback;
