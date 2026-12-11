-- Secure, Vault-backed five-minute schedule for the Al Ezz TV notification dispatcher.
create extension if not exists pg_cron;
create extension if not exists pg_net with schema extensions;

do $$
begin
  if not exists (
    select 1 from vault.secrets
    where name = 'aseel_notification_dispatch_secret'
  ) then
    perform vault.create_secret(
      gen_random_uuid()::text || gen_random_uuid()::text || gen_random_uuid()::text,
      'aseel_notification_dispatch_secret',
      'Private bearer token used only by pg_cron to invoke the Al Ezz TV notification dispatcher.'
    );
  end if;
end;
$$;

create or replace function public.aseel_verify_notification_dispatch_secret(p_secret text)
returns boolean
language sql
security definer
set search_path = public, pg_temp
as $$
  select coalesce((
    select decrypted_secret = p_secret
    from vault.decrypted_secrets
    where name = 'aseel_notification_dispatch_secret'
    limit 1
  ), false);
$$;

revoke all on function public.aseel_verify_notification_dispatch_secret(text) from public, anon, authenticated;
grant execute on function public.aseel_verify_notification_dispatch_secret(text) to service_role;

select cron.schedule(
  'aseel-notification-dispatch',
  '*/5 * * * *',
  $job$
    select net.http_post(
      url := 'https://qyzmlwtvzzgooccqxglq.supabase.co/functions/v1/aseel-notification-dispatch',
      headers := jsonb_build_object(
        'Content-Type', 'application/json',
        'x-notification-secret',
        (select decrypted_secret from vault.decrypted_secrets where name = 'aseel_notification_dispatch_secret')
      ),
      body := '{}'::jsonb,
      timeout_milliseconds := 60000
    );
  $job$
);