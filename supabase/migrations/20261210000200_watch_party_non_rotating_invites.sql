-- Multiple non-rotating invitation links per watch room.
-- Existing room invite_code_hash remains valid for backward compatibility.

create table if not exists public.aseel_watch_room_invites (
  id uuid primary key default gen_random_uuid(),
  room_id uuid not null references public.aseel_watch_rooms(id) on delete cascade,
  invite_code_hash text not null unique,
  created_by uuid not null references auth.users(id) on delete cascade,
  created_at timestamptz not null default now(),
  expires_at timestamptz not null,
  revoked_at timestamptz
);

-- Non-partial indexes are required for efficient FK cascades, including revoked invites.
create index if not exists aseel_watch_room_invites_room_idx
  on public.aseel_watch_room_invites(room_id, expires_at desc);
create index if not exists aseel_watch_room_invites_creator_idx
  on public.aseel_watch_room_invites(created_by);

alter table public.aseel_watch_room_invites enable row level security;
revoke all on table public.aseel_watch_room_invites from public, anon, authenticated, service_role;

-- Issuing a new share link no longer invalidates links already sent to other people.
create or replace function public.aseel_watch_room_issue_invite(p_room_id uuid)
returns text
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_code text;
  v_expires_at timestamptz;
begin
  if auth.uid() is null then raise exception 'authentication required'; end if;

  select r.expires_at into v_expires_at
    from public.aseel_watch_rooms r
   where r.id = p_room_id and r.host_user_id = auth.uid()
     and r.status = 'active' and r.expires_at > now()
   for update;

  if v_expires_at is null then
    raise exception 'only the host can invite to an active room';
  end if;

  v_code := upper(substr(encode(gen_random_bytes(8), 'hex'), 1, 8));
  insert into public.aseel_watch_room_invites
    (room_id, invite_code_hash, created_by, expires_at)
  values
    (p_room_id, encode(digest(v_code, 'sha256'), 'hex'), auth.uid(), v_expires_at);

  return v_code;
end;
$$;

-- Accept either the original room code or any unrevoked share link.
create or replace function public.aseel_join_watch_room(p_invite_code text)
returns uuid
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_room_id uuid;
  v_member_count integer;
  v_code_hash text := encode(digest(upper(trim(p_invite_code)), 'sha256'), 'hex');
begin
  if auth.uid() is null then raise exception 'authentication required'; end if;
  if not exists (
    select 1 from public.aseel_customer_accounts a
    where a.user_id = auth.uid() and a.is_active = true
      and (a.expires_at is null or a.expires_at > now())
  ) then raise exception 'active subscription required'; end if;

  select r.id into v_room_id
    from public.aseel_watch_rooms r
   where r.status = 'active' and r.expires_at > now()
     and (
       r.invite_code_hash = v_code_hash
       or exists (
         select 1 from public.aseel_watch_room_invites i
         where i.room_id = r.id and i.invite_code_hash = v_code_hash
           and i.revoked_at is null and i.expires_at > now()
       )
     )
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

-- Revocation/room closure invalidates every share link immediately.
create or replace function public.aseel_watch_room_close(p_room_id uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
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

  update public.aseel_watch_room_invites
     set revoked_at = now()
   where room_id = p_room_id and revoked_at is null;
end;
$$;

revoke all on function public.aseel_watch_room_issue_invite(uuid) from public, anon;
revoke all on function public.aseel_join_watch_room(text) from public, anon;
grant execute on function public.aseel_watch_room_issue_invite(uuid) to authenticated;
grant execute on function public.aseel_join_watch_room(text) to authenticated;
