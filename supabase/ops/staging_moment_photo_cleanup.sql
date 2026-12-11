-- Only run with the explicit Staging project target. Reuse the existing
-- Vault-managed webhook key with a distinct HMAC scope and no raw secret in pg_net.
do $$
begin
  if not exists(select 1 from vault.decrypted_secrets where name='mitzone_staging_push_webhook') then
    raise exception 'Staging webhook configuration unavailable';
  end if;
end
$$;
select cron.schedule('mitzone-moment-photo-cleanup','2,7,12,17,22,27,32,37,42,47,52,57 * * * *',$job$
with auth as (
  select floor(extract(epoch from clock_timestamp()))::bigint::text as stamp, decrypted_secret as secret
  from vault.decrypted_secrets where name='mitzone_staging_push_webhook'
)
select net.http_post(
  url:='https://arnikuoruzadqydhqfoj.supabase.co/functions/v1/moment-photos?job=cleanup',
  headers:=jsonb_build_object(
    'Content-Type','application/json',
    'x-mitzone-webhook-timestamp',stamp,
    'x-mitzone-webhook-signature',encode(extensions.hmac(stamp||':moment-photos:cleanup',secret,'sha256'),'hex')),
  body:=jsonb_build_object(),
  timeout_milliseconds:=55000)
from auth
$job$);
