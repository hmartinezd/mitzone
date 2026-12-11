-- Read-only operator check. No secrets, file keys, or user details are returned.
select jobname,schedule,active,
  (select max(end_time) from cron.job_run_details d
   where d.jobid=j.jobid and d.status='succeeded') as last_dispatch
from cron.job j where jobname='mitzone-moment-photo-cleanup';

select count(*) as pending_jobs, count(*) filter(where due_at <= now()) as due_jobs
from public.moment_photo_jobs;
