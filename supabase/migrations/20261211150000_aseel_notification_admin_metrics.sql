-- Admin-only notification delivery metrics for the Al Ezz TV control panel.
create or replace function public.aseel_admin_notification_stats(p_days integer default 30)
returns table (
  metric_date date,
  notifications_created bigint,
  unread_notifications bigint,
  push_sent bigint,
  push_failed bigint,
  push_pending bigint
)
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  if not exists (
    select 1 from public.aseel_admins a
    where a.user_id = auth.uid() and a.active = true
  ) then
    raise exception 'admin access required' using errcode = '42501';
  end if;

  return query
  with days as (
    select generate_series(
      current_date - greatest(1, least(coalesce(p_days,30),90)) + 1,
      current_date,
      interval '1 day'
    )::date as day
  ), notices as (
    select n.created_at::date as day, count(*) as total,
      count(*) filter (where n.read_at is null) as unread
    from public.aseel_notifications n
    where n.created_at >= current_date - greatest(1, least(coalesce(p_days,30),90)) + 1
    group by n.created_at::date
  ), pushes as (
    select o.created_at::date as day,
      count(*) filter (where o.status = 'sent') as sent,
      count(*) filter (where o.status = 'failed') as failed,
      count(*) filter (where o.status in ('pending','processing')) as pending
    from public.aseel_notification_outbox o
    where o.created_at >= current_date - greatest(1, least(coalesce(p_days,30),90)) + 1
    group by o.created_at::date
  )
  select d.day, coalesce(n.total,0), coalesce(n.unread,0),
    coalesce(p.sent,0), coalesce(p.failed,0), coalesce(p.pending,0)
  from days d left join notices n on n.day=d.day
  left join pushes p on p.day=d.day
  order by d.day;
end;
$$;
revoke all on function public.aseel_admin_notification_stats(integer) from public, anon;
grant execute on function public.aseel_admin_notification_stats(integer) to authenticated;
