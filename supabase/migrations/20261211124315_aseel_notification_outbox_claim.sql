-- Atomically claim notification outbox jobs to prevent duplicate push sends.
create or replace function public.aseel_claim_notification_outbox(p_limit integer default 100)
returns table(id uuid, notification_id uuid, user_id uuid, attempts integer)
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  if coalesce(auth.role(),'') <> 'service_role' then
    raise exception 'service role required' using errcode = '42501';
  end if;
  return query
  with candidates as (
    select o.id
    from public.aseel_notification_outbox o
    where (
        (o.status in ('pending','failed') and o.available_at <= now())
        or (o.status = 'processing' and o.locked_at < now() - interval '15 minutes')
      )
      and o.attempts < 8
    order by o.available_at, o.created_at
    limit greatest(1, least(coalesce(p_limit,100),500))
    for update skip locked
  )
  update public.aseel_notification_outbox o
  set status='processing', locked_at=now(), attempts=o.attempts+1
  from candidates c
  where o.id=c.id
  returning o.id,o.notification_id,o.user_id,o.attempts;
end;
$$;
revoke all on function public.aseel_claim_notification_outbox(integer) from public, anon, authenticated;
grant execute on function public.aseel_claim_notification_outbox(integer) to service_role;
