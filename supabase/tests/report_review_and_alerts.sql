begin;
do $$ begin
  if current_database() not like 'mitzone_test_%' or inet_server_addr() is not null then
    raise exception 'Only disposable local socket database is allowed';
  end if;
end $$;
create function pg_temp.assert_true(ok boolean, context text) returns void language plpgsql as $$
begin
  if ok is distinct from true then raise exception 'Failed: %', context; end if;
end $$;
create function pg_temp.assert_denied(statement text) returns void language plpgsql as $$
begin
  execute statement;
  raise exception 'Expected permission denial: %', statement;
exception when insufficient_privilege then null;
end $$;

insert into auth.users(id) values ('00000000-0000-0000-0000-000000000601'), ('00000000-0000-0000-0000-000000000602'), ('00000000-0000-0000-0000-000000000603');
insert into mitzone_moderation.reviewers(user_id) values ('00000000-0000-0000-0000-000000000603');
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000601',true);
insert into public.reports(reporter_user_id, reported_user_id, reason, details)
values ('00000000-0000-0000-0000-000000000601','00000000-0000-0000-0000-000000000602','safetyConcern','Synthetic example only');
select pg_temp.assert_denied('select * from public.list_mitzone_reports()');
select pg_temp.assert_denied('select * from public.claim_mitzone_report_alerts()');
select pg_temp.assert_denied('select * from mitzone_moderation.reviewers');
select pg_temp.assert_denied('select * from public.reports');
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000603',true);
select pg_temp.assert_true((select count(*)=1 from public.list_mitzone_reports() where details='Synthetic example only'), 'enrolled reviewer can read scoped queue');
select pg_temp.assert_denied('select * from public.reports');
select pg_temp.assert_denied('select * from public.claim_mitzone_report_alerts()');
reset role;
set local role service_role;
select pg_temp.assert_true((select count(*)=1 and bool_and(set_config('mitzone.test_report',report_id::text,true) is not null and set_config('mitzone.test_lease',lease_token::text,true) is not null) from public.claim_mitzone_report_alerts()), 'claim one alert');
select pg_temp.assert_true((select count(*)=0 from public.claim_mitzone_report_alerts()), 'ongoing lease prevents repeat claim');
select pg_temp.assert_true(not public.finish_mitzone_report_alert(current_setting('mitzone.test_report')::uuid,gen_random_uuid()),'wrong lease rejected');
select pg_temp.assert_true(public.finish_mitzone_report_alert(current_setting('mitzone.test_report')::uuid,current_setting('mitzone.test_lease')::uuid),'provider success recorded once');
select pg_temp.assert_true(not public.finish_mitzone_report_alert(current_setting('mitzone.test_report')::uuid,current_setting('mitzone.test_lease')::uuid),'duplicate acknowledgement rejected');
reset role;
select pg_temp.assert_true((select count(*)=1 from mitzone_moderation.report_alerts where sent_at is not null and attempts=1),'single acknowledgement persisted');
update mitzone_moderation.report_alerts set sent_at=null, available_at=now(), first_attempt_at=now()-interval '24 hours';
set local role service_role;
select pg_temp.assert_true((select count(*)=0 from public.claim_mitzone_report_alerts()), 'stale alerts require manual reconciliation');
reset role;
delete from mitzone_moderation.reviewers;
set local role authenticated;
select pg_temp.assert_denied('select * from public.list_mitzone_reports()');
reset role;
rollback;
