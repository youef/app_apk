-- Watch-party host-appointed moderators and explicit synchronized playback controls.
-- Source migration only: review/reconcile the full migration chain before any deployment.

alter table public.aseel_watch_room_members
  add column if not exists is_moderator boolean not null default false;

alter table public.aseel_watch_rooms
  add column if not exists playback_controller_user_id uuid;

-- Only the room host may appoint or remove a moderator. A moderator cannot
-- promote another member, promote themselves, or grant host privileges.
create or replace function public.aseel_watch_room_set_moderator(
  p_room_id uuid,
  p_user_id uuid,
  p_is_moderator boolean
)
returns void
language plpgsql
security definer
set search_path = public
as $set_moderator$
declare
  v_host_user_id uuid;
begin
  if auth.uid() is null then raise exception 'authentication required'; end if;

  select r.host_user_id into v_host_user_id
    from public.aseel_watch_rooms r
   where r.id = p_room_id and r.status = 'active' and r.expires_at > now()
   for update;

  if v_host_user_id is null then raise exception 'active watch room required'; end if;
  if v_host_user_id <> auth.uid() then raise exception 'only the host can manage moderators'; end if;
  if p_user_id is null or p_user_id = v_host_user_id then
    raise exception 'the host cannot be changed into a moderator';
  end if;

  update public.aseel_watch_room_members
     set is_moderator = coalesce(p_is_moderator, false)
   where room_id = p_room_id and user_id = p_user_id and is_host = false;

  if not found then raise exception 'target must be a room participant'; end if;

  if not p_is_moderator then
    update public.aseel_watch_rooms
       set playback_controller_user_id = null,
           playback_controller_device_id = null,
           playback_controller_lease_until = null
     where id = p_room_id and playback_controller_user_id = p_user_id;
  end if;
end;
$set_moderator$;

-- Replace the room roster RPC because its returned row now includes moderator role.
drop function if exists public.aseel_watch_room_people(uuid);
create function public.aseel_watch_room_people(p_room_id uuid)
returns table (
  user_id uuid,
  display_name text,
  city text,
  is_host boolean,
  is_moderator boolean,
  is_present boolean,
  last_seen_at timestamptz
)
language plpgsql
security definer
set search_path = public
as $people$
begin
  if auth.uid() is null or not exists (
    select 1 from public.aseel_watch_room_members m
    where m.room_id = p_room_id and m.user_id = auth.uid()
  ) then raise exception 'room membership required'; end if;

  return query
  select m.user_id,
         coalesce(nullif(a.username, ''), 'مشاهد'),
         coalesce(d.city, m.city),
         m.is_host,
         m.is_moderator,
         (
           coalesce(d.is_present, (m.is_present and m.last_seen_at > now() - interval '75 seconds'))
           and r.status = 'active' and r.expires_at > now()
         ),
         coalesce(d.last_seen_at, m.last_seen_at)
    from public.aseel_watch_room_members m
    join public.aseel_watch_rooms r on r.id = m.room_id
    left join public.aseel_customer_accounts a on a.user_id = m.user_id
    left join lateral (
      select
        bool_or(x.is_present and x.last_seen_at > now() - interval '75 seconds') as is_present,
        (array_agg(x.city order by x.last_seen_at desc) filter (where x.city is not null))[1] as city,
        max(x.last_seen_at) as last_seen_at
      from public.aseel_watch_room_devices x
      where x.room_id = m.room_id and x.user_id = m.user_id
    ) d on true
   where m.room_id = p_room_id
   order by m.is_host desc, m.is_moderator desc, m.joined_at asc;
end;
$people$;

-- Host and host-appointed moderators may publish playback state. Everyone else
-- remains read-only. The latest accepted command wins; the controller columns
-- are retained as diagnostics, not as a lock that blocks the other authorized role.
create or replace function public.aseel_update_watch_room_state(
  p_room_id uuid,
  p_position_ms bigint,
  p_is_playing boolean,
  p_playback_rate numeric,
  p_device_id text
)
returns bigint
language plpgsql
security definer
set search_path = public
as $update_state$
declare
  v_version bigint;
  v_device_id text := coalesce(nullif(trim(p_device_id), ''), 'legacy');
begin
  if auth.uid() is null or not exists (
    select 1 from public.aseel_watch_room_members m
    where m.room_id = p_room_id and m.user_id = auth.uid()
      and (m.is_host or m.is_moderator)
  ) then raise exception 'host or moderator role required to control playback'; end if;

  if length(v_device_id) > 128 then raise exception 'invalid device identifier'; end if;

  update public.aseel_watch_rooms
     set playback_position_ms = greatest(0, p_position_ms),
         is_playing = coalesce(p_is_playing, false),
         playback_rate = least(2.0, greatest(0.5, coalesce(p_playback_rate, 1.0))),
         state_version = state_version + 1,
         playback_controller_user_id = auth.uid(),
         playback_controller_device_id = v_device_id,
         playback_controller_lease_until = now() + interval '20 seconds'
   where id = p_room_id and status = 'active' and expires_at > now()
  returning state_version into v_version;

  if v_version is null then raise exception 'watch room is no longer active'; end if;
  return v_version;
end;
$update_state$;

-- Keep the legacy overload, but route it through the same role authorization.
create or replace function public.aseel_update_watch_room_state(
  p_room_id uuid,
  p_position_ms bigint,
  p_is_playing boolean,
  p_playback_rate numeric default 1.0
)
returns bigint
language plpgsql
security definer
set search_path = public
as $legacy_update$
begin
  return public.aseel_update_watch_room_state(
    p_room_id, p_position_ms, p_is_playing, p_playback_rate, 'legacy'
  );
end;
$legacy_update$;

revoke all on function public.aseel_watch_room_set_moderator(uuid, uuid, boolean) from public, anon;
revoke all on function public.aseel_watch_room_people(uuid) from public, anon;
revoke all on function public.aseel_update_watch_room_state(uuid, bigint, boolean, numeric, text) from public, anon;
revoke all on function public.aseel_update_watch_room_state(uuid, bigint, boolean, numeric) from public, anon;
grant execute on function public.aseel_watch_room_set_moderator(uuid, uuid, boolean) to authenticated;
grant execute on function public.aseel_watch_room_people(uuid) to authenticated;
grant execute on function public.aseel_update_watch_room_state(uuid, bigint, boolean, numeric, text) to authenticated;
grant execute on function public.aseel_update_watch_room_state(uuid, bigint, boolean, numeric) to authenticated;
