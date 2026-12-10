-- Watch-party hardening: per-device presence, host playback lease,
-- active-room message policy, membership helper protection, and serialized capacity checks.
-- This migration is additive and keeps the existing account-level membership key.

create table if not exists public.aseel_watch_room_devices (
  room_id uuid not null,
  user_id uuid not null,
  device_id text not null check (length(trim(device_id)) between 1 and 128),
  city text,
  is_present boolean not null default true,
  last_seen_at timestamptz not null default now(),
  created_at timestamptz not null default now(),
  constraint aseel_watch_room_devices_pkey primary key (room_id, user_id, device_id),
  constraint aseel_watch_room_devices_member_fkey
    foreign key (room_id, user_id)
    references public.aseel_watch_room_members(room_id, user_id)
    on delete cascade
);

create index if not exists aseel_watch_room_devices_presence_idx
  on public.aseel_watch_room_devices(room_id, is_present, last_seen_at desc);
create index if not exists aseel_watch_room_devices_user_idx
  on public.aseel_watch_room_devices(user_id, last_seen_at desc);

-- Preserve current presence/city while transitioning existing members to the new model.
insert into public.aseel_watch_room_devices
  (room_id, user_id, device_id, city, is_present, last_seen_at, created_at)
select room_id, user_id, 'legacy', city, is_present, last_seen_at, joined_at
from public.aseel_watch_room_members
on conflict (room_id, user_id, device_id) do nothing;

alter table public.aseel_watch_room_devices enable row level security;
revoke all on table public.aseel_watch_room_devices from public, anon, authenticated, service_role;

alter table public.aseel_watch_rooms
  add column if not exists playback_controller_device_id text,
  add column if not exists playback_controller_lease_until timestamptz;

-- A SECURITY DEFINER helper must never answer questions about another user's membership.
create or replace function public.aseel_is_watch_room_member(
  p_room_id uuid,
  p_user_id uuid default auth.uid()
)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select auth.uid() is not null
     and p_user_id = auth.uid()
     and exists (
       select 1
       from public.aseel_watch_room_members m
       where m.room_id = p_room_id
         and m.user_id = auth.uid()
     );
$$;

revoke all on function public.aseel_is_watch_room_member(uuid, uuid) from public, anon;
grant execute on function public.aseel_is_watch_room_member(uuid, uuid) to authenticated;

-- Keep old clients working by mapping them to the legacy device identity.
create or replace function public.aseel_watch_room_heartbeat(
  p_room_id uuid,
  p_city text,
  p_device_id text
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_user_id uuid := auth.uid();
  v_device_id text := coalesce(nullif(trim(p_device_id), ''), 'legacy');
  v_city text := nullif(left(trim(coalesce(p_city, '')), 80), '');
begin
  if v_user_id is null then raise exception 'authentication required'; end if;
  if length(v_device_id) > 128 then raise exception 'invalid device identifier'; end if;
  if not exists (
    select 1 from public.aseel_watch_rooms r
    join public.aseel_watch_room_members m on m.room_id = r.id
    where r.id = p_room_id and m.user_id = v_user_id
      and r.status = 'active' and r.expires_at > now()
  ) then raise exception 'active room membership required'; end if;

  insert into public.aseel_watch_room_devices
    (room_id, user_id, device_id, city, is_present, last_seen_at)
  values (p_room_id, v_user_id, v_device_id, v_city, true, now())
  on conflict (room_id, user_id, device_id) do update
    set city = coalesce(excluded.city, public.aseel_watch_room_devices.city),
        is_present = true,
        last_seen_at = now();

  update public.aseel_watch_room_members
     set is_present = true,
         last_seen_at = now(),
         city = coalesce(v_city, city)
   where room_id = p_room_id and user_id = v_user_id;
end;
$$;

create or replace function public.aseel_watch_room_heartbeat(
  p_room_id uuid,
  p_city text default null
)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  perform public.aseel_watch_room_heartbeat(p_room_id, p_city, 'legacy');
end;
$$;

create or replace function public.aseel_watch_room_leave(
  p_room_id uuid,
  p_device_id text
)
returns void
language plpgsql
security definer
set search_path = public
as $leave_device$
declare
  v_user_id uuid := auth.uid();
  v_device_id text := coalesce(nullif(trim(p_device_id), ''), 'legacy');
begin
  if v_user_id is null then raise exception 'authentication required'; end if;
  update public.aseel_watch_room_devices
     set is_present = false, last_seen_at = now()
   where room_id = p_room_id and user_id = v_user_id and device_id = v_device_id;
  if not found then raise exception 'device membership required'; end if;

  update public.aseel_watch_room_members m
     set is_present = exists (
       select 1 from public.aseel_watch_room_devices d
       where d.room_id = m.room_id and d.user_id = m.user_id
         and d.is_present and d.last_seen_at > now() - interval '75 seconds'
     ),
     last_seen_at = now()
   where m.room_id = p_room_id and m.user_id = v_user_id;

  -- If this was the controlling host device, let another host device take over immediately.
  update public.aseel_watch_rooms
     set playback_controller_device_id = null,
         playback_controller_lease_until = null
   where id = p_room_id and host_user_id = v_user_id
     and playback_controller_device_id = v_device_id;
end;
$leave_device$;

create or replace function public.aseel_watch_room_leave(p_room_id uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  perform public.aseel_watch_room_leave(p_room_id, 'legacy');
end;
$$;

create or replace function public.aseel_watch_room_resume(p_room_id uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  perform public.aseel_watch_room_heartbeat(p_room_id, null, 'legacy');
end;
$$;

create or replace function public.aseel_watch_room_people(p_room_id uuid)
returns table (
  user_id uuid,
  display_name text,
  city text,
  is_host boolean,
  is_present boolean,
  last_seen_at timestamptz
)
language plpgsql
security definer
set search_path = public
as $$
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
   order by m.is_host desc, m.joined_at asc;
end;
$$;

-- Return only active rooms in which the authenticated account is already a member.
-- This prevents the "my sessions" page from exposing other users' open rooms.
create or replace function public.aseel_watch_my_rooms()
returns table (
  id uuid,
  host_user_id uuid,
  title text,
  item_type text,
  item_id text,
  item_title text,
  playback_position_ms bigint,
  is_playing boolean,
  playback_rate numeric,
  state_version bigint,
  status text,
  expires_at timestamptz,
  is_host boolean,
  member_count integer
)
language sql
stable
security definer
set search_path = public
as $my_rooms$
  select r.id, r.host_user_id, r.title, r.item_type, r.item_id, r.item_title,
         r.playback_position_ms, r.is_playing, r.playback_rate, r.state_version,
         r.status, r.expires_at, m.is_host,
         (select count(*)::integer from public.aseel_watch_room_members count_members
           where count_members.room_id = r.id)
    from public.aseel_watch_rooms r
    join public.aseel_watch_room_members m on m.room_id = r.id
   where auth.uid() is not null
     and m.user_id = auth.uid()
     and r.status = 'active'
     and r.expires_at > now()
   order by r.created_at desc;
$my_rooms$;

revoke all on function public.aseel_watch_my_rooms() from public, anon;
grant execute on function public.aseel_watch_my_rooms() to authenticated;

-- Ending a room immediately marks every device offline and releases the host lease.
create or replace function public.aseel_watch_room_close(p_room_id uuid)
returns void
language plpgsql
security definer
set search_path = public
as $close_room$
begin
  update public.aseel_watch_rooms
     set status = 'ended',
         is_playing = false,
         state_version = state_version + 1,
         playback_controller_device_id = null,
         playback_controller_lease_until = null
   where id = p_room_id and host_user_id = auth.uid() and status = 'active';
  if not found then raise exception 'only the host can end an active room'; end if;

  update public.aseel_watch_room_members
     set is_present = false, last_seen_at = now()
   where room_id = p_room_id;

  update public.aseel_watch_room_devices
     set is_present = false, last_seen_at = now()
   where room_id = p_room_id;
end;
$close_room$;

-- Serialize the capacity check by locking the room row before counting/inserting.
create or replace function public.aseel_join_watch_room(p_invite_code text)
returns uuid
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_room_id uuid;
  v_member_count integer;
begin
  if auth.uid() is null then raise exception 'authentication required'; end if;
  if not exists (
    select 1 from public.aseel_customer_accounts a
    where a.user_id = auth.uid() and a.is_active = true
      and (a.expires_at is null or a.expires_at > now())
  ) then raise exception 'active subscription required'; end if;

  select r.id into v_room_id
    from public.aseel_watch_rooms r
   where r.invite_code_hash = encode(digest(upper(trim(p_invite_code)), 'sha256'), 'hex')
     and r.status = 'active' and r.expires_at > now()
   for update;

  if v_room_id is null then raise exception 'invalid or expired invitation'; end if;

  select count(*) into v_member_count
    from public.aseel_watch_room_members m
   where m.room_id = v_room_id;

  if v_member_count >= 12 and not exists (
    select 1 from public.aseel_watch_room_members m
    where m.room_id = v_room_id and m.user_id = auth.uid()
  ) then raise exception 'watch room is full'; end if;

  insert into public.aseel_watch_room_members(room_id, user_id, is_present, last_seen_at)
  values (v_room_id, auth.uid(), true, now())
  on conflict (room_id, user_id) do update
    set last_seen_at = now(), is_present = true;
  return v_room_id;
end;
$$;

-- Signaling inserts are also disabled once a room ends or expires.
drop policy if exists watch_room_signals_send on public.aseel_watch_room_signals;
create policy watch_room_signals_send
  on public.aseel_watch_room_signals
  for insert to authenticated
  with check (
    sender_user_id = auth.uid()
    and public.aseel_is_watch_room_member(room_id, auth.uid())
    and exists (
      select 1 from public.aseel_watch_rooms r
      where r.id = room_id and r.status = 'active' and r.expires_at > now()
    )
  );

-- One host device owns playback control at a time; the lease expires if that device disappears.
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
as $$
declare
  v_version bigint;
  v_device_id text := coalesce(nullif(trim(p_device_id), ''), 'legacy');
begin
  if auth.uid() is null or not exists (
    select 1 from public.aseel_watch_room_members m
    where m.room_id = p_room_id and m.user_id = auth.uid() and m.is_host
  ) then raise exception 'only the host can control synchronized playback'; end if;
  if length(v_device_id) > 128 then raise exception 'invalid device identifier'; end if;

  update public.aseel_watch_rooms
     set playback_position_ms = greatest(0, p_position_ms),
         is_playing = p_is_playing,
         playback_rate = least(2.0, greatest(0.5, p_playback_rate)),
         state_version = state_version + 1,
         playback_controller_device_id = v_device_id,
         playback_controller_lease_until = now() + interval '20 seconds'
   where id = p_room_id and status = 'active' and expires_at > now()
     and (
       playback_controller_device_id is null
       or playback_controller_device_id = v_device_id
       or playback_controller_lease_until is null
       or playback_controller_lease_until < now()
     )
  returning state_version into v_version;

  if v_version is null then
    select r.state_version into v_version
      from public.aseel_watch_rooms r
     where r.id = p_room_id and r.status = 'active' and r.expires_at > now();
    if v_version is null then raise exception 'watch room is no longer active'; end if;
    -- Negative version means another host device currently owns the control lease.
    return -(v_version + 1);
  end if;
  return v_version;
end;
$$;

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
as $$
begin
  return public.aseel_update_watch_room_state(
    p_room_id, p_position_ms, p_is_playing, p_playback_rate, 'legacy'
  );
end;
$$;

-- A member may read history, but new messages are accepted only while the room is live.
drop policy if exists watch_room_messages_send on public.aseel_watch_room_messages;
create policy watch_room_messages_send
  on public.aseel_watch_room_messages
  for insert to authenticated
  with check (
    sender_user_id = auth.uid()
    and public.aseel_is_watch_room_member(room_id, auth.uid())
    and exists (
      select 1 from public.aseel_watch_rooms r
      where r.id = room_id and r.status = 'active' and r.expires_at > now()
    )
  );

revoke all on function public.aseel_watch_room_heartbeat(uuid, text, text) from public, anon;
revoke all on function public.aseel_watch_room_leave(uuid, text) from public, anon;
revoke all on function public.aseel_update_watch_room_state(uuid, bigint, boolean, numeric, text) from public, anon;
grant execute on function public.aseel_watch_room_heartbeat(uuid, text, text) to authenticated;
grant execute on function public.aseel_watch_room_leave(uuid, text) to authenticated;
grant execute on function public.aseel_update_watch_room_state(uuid, bigint, boolean, numeric, text) to authenticated;
