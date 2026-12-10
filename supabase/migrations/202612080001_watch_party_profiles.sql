-- Applied to Supabase project qyzmlwtvzzgooccqxglq (smart-tv-plus).
-- Private watch-party foundation and account-owned viewer profiles.
create extension if not exists pgcrypto with schema extensions;

create table if not exists public.aseel_profiles (
  id uuid primary key default gen_random_uuid(),
  owner_user_id uuid not null references auth.users(id) on delete cascade,
  display_name text not null check (length(trim(display_name)) between 1 and 40),
  avatar_key text not null default 'person.fill',
  is_kids boolean not null default false,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index if not exists aseel_profiles_owner_idx on public.aseel_profiles(owner_user_id, created_at);
alter table public.aseel_profiles enable row level security;
drop policy if exists "profiles_owner_all" on public.aseel_profiles;
create policy "profiles_owner_all" on public.aseel_profiles for all to authenticated
using (owner_user_id = auth.uid()) with check (owner_user_id = auth.uid());

create or replace function public.aseel_limit_profiles()
returns trigger language plpgsql security definer set search_path=public
as $$
begin
  if (select count(*) from public.aseel_profiles where owner_user_id=new.owner_user_id) >= 6 then
    raise exception 'maximum of six viewer profiles per account';
  end if;
  return new;
end $$;
drop trigger if exists aseel_profiles_limit on public.aseel_profiles;
create trigger aseel_profiles_limit before insert on public.aseel_profiles
for each row execute function public.aseel_limit_profiles();

alter table public.aseel_watch_history add column if not exists profile_id uuid references public.aseel_profiles(id) on delete set null;
alter table public.aseel_watch_progress add column if not exists profile_id uuid references public.aseel_profiles(id) on delete set null;
alter table public.aseel_favorites add column if not exists profile_id uuid references public.aseel_profiles(id) on delete set null;
create index if not exists aseel_watch_history_profile_idx on public.aseel_watch_history(profile_id, watched_at desc);
create index if not exists aseel_watch_progress_profile_idx on public.aseel_watch_progress(profile_id, updated_at desc);
create index if not exists aseel_favorites_profile_idx on public.aseel_favorites(profile_id);

create or replace function public.aseel_validate_profile_owner()
returns trigger language plpgsql security definer set search_path=public
as $$
begin
  if new.profile_id is not null and not exists (
    select 1 from public.aseel_profiles p
    where p.id=new.profile_id and p.owner_user_id=new.user_id
  ) then raise exception 'profile does not belong to this account'; end if;
  return new;
end $$;
drop trigger if exists aseel_watch_history_profile_owner on public.aseel_watch_history;
create trigger aseel_watch_history_profile_owner before insert or update of profile_id,user_id on public.aseel_watch_history for each row execute function public.aseel_validate_profile_owner();
drop trigger if exists aseel_watch_progress_profile_owner on public.aseel_watch_progress;
create trigger aseel_watch_progress_profile_owner before insert or update of profile_id,user_id on public.aseel_watch_progress for each row execute function public.aseel_validate_profile_owner();
drop trigger if exists aseel_favorites_profile_owner on public.aseel_favorites;
create trigger aseel_favorites_profile_owner before insert or update of profile_id,user_id on public.aseel_favorites for each row execute function public.aseel_validate_profile_owner();

create table if not exists public.aseel_watch_rooms (
  id uuid primary key default gen_random_uuid(),
  host_user_id uuid not null references auth.users(id) on delete cascade,
  invite_code_hash text not null unique,
  title text not null default 'جلسة مشاهدة' check (length(title) <= 80),
  item_type text not null check (item_type in ('movie','series','episode','channel')),
  item_id text not null,
  item_title text not null,
  playback_position_ms bigint not null default 0 check (playback_position_ms >= 0),
  is_playing boolean not null default false,
  playback_rate numeric(4,2) not null default 1.00 check (playback_rate between 0.5 and 2.0),
  state_version bigint not null default 0,
  status text not null default 'active' check (status in ('active','ended')),
  created_at timestamptz not null default now(),
  expires_at timestamptz not null default (now() + interval '8 hours')
);
create index if not exists aseel_watch_rooms_active_idx on public.aseel_watch_rooms(status, expires_at);

create table if not exists public.aseel_watch_room_members (
  room_id uuid not null references public.aseel_watch_rooms(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  joined_at timestamptz not null default now(),
  last_seen_at timestamptz not null default now(),
  is_host boolean not null default false,
  primary key(room_id,user_id)
);
create index if not exists aseel_watch_room_members_user_idx on public.aseel_watch_room_members(user_id);

create table if not exists public.aseel_watch_room_messages (
  id uuid primary key default gen_random_uuid(),
  room_id uuid not null references public.aseel_watch_rooms(id) on delete cascade,
  sender_user_id uuid not null references auth.users(id) on delete cascade,
  body text not null check (length(trim(body)) between 1 and 1200),
  created_at timestamptz not null default now()
);
create index if not exists aseel_watch_room_messages_room_idx on public.aseel_watch_room_messages(room_id,created_at);

create table if not exists public.aseel_watch_room_signals (
  id uuid primary key default gen_random_uuid(),
  room_id uuid not null references public.aseel_watch_rooms(id) on delete cascade,
  sender_user_id uuid not null references auth.users(id) on delete cascade,
  target_user_id uuid not null references auth.users(id) on delete cascade,
  signal_type text not null check (signal_type in ('offer','answer','ice','hangup')),
  payload jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now()
);
create index if not exists aseel_watch_room_signals_target_idx on public.aseel_watch_room_signals(room_id,target_user_id,created_at);

alter table public.aseel_watch_rooms enable row level security;
alter table public.aseel_watch_room_members enable row level security;
alter table public.aseel_watch_room_messages enable row level security;
alter table public.aseel_watch_room_signals enable row level security;

-- SECURITY DEFINER membership helper avoids recursive RLS evaluation.
-- A caller can only test their own membership, never another account's UUID.
create or replace function public.aseel_is_watch_room_member(
  p_room_id uuid,
  p_user_id uuid default auth.uid()
)
returns boolean
language sql
stable
security definer
set search_path = public
as $
  select auth.uid() is not null
     and p_user_id = auth.uid()
     and exists (
       select 1 from public.aseel_watch_room_members m
       where m.room_id = p_room_id and m.user_id = auth.uid()
     );
$;
revoke all on function public.aseel_is_watch_room_member(uuid, uuid) from public, anon;
grant execute on function public.aseel_is_watch_room_member(uuid, uuid) to authenticated;

-- SECURITY DEFINER membership helper prevents recursive RLS policies on the
-- membership table from querying that same table through its own policy.
create or replace function public.aseel_is_watch_room_member(
  p_room_id uuid,
  p_user_id uuid default auth.uid()
)
returns boolean
language sql
stable
security definer
set search_path = public
as $member_check$
  select auth.uid() is not null
     and p_user_id = auth.uid()
     and exists (
       select 1 from public.aseel_watch_room_members m
       where m.room_id = p_room_id and m.user_id = auth.uid()
     );
$member_check$;
revoke all on function public.aseel_is_watch_room_member(uuid, uuid) from public, anon;
grant execute on function public.aseel_is_watch_room_member(uuid, uuid) to authenticated;

drop policy if exists "watch_room_member_read" on public.aseel_watch_rooms;
create policy "watch_room_member_read" on public.aseel_watch_rooms for select to authenticated
using (public.aseel_is_watch_room_member(id, auth.uid()));

drop policy if exists "watch_room_members_read" on public.aseel_watch_room_members;
create policy "watch_room_members_read" on public.aseel_watch_room_members for select to authenticated
using (public.aseel_is_watch_room_member(room_id, auth.uid()));

drop policy if exists "watch_room_messages_read" on public.aseel_watch_room_messages;
create policy "watch_room_messages_read" on public.aseel_watch_room_messages for select to authenticated
using (public.aseel_is_watch_room_member(room_id, auth.uid()));

drop policy if exists "watch_room_messages_send" on public.aseel_watch_room_messages;
create policy "watch_room_messages_send" on public.aseel_watch_room_messages for insert to authenticated
with check (
  sender_user_id = auth.uid()
  and public.aseel_is_watch_room_member(room_id, auth.uid())
  and exists (
    select 1 from public.aseel_watch_rooms r
    where r.id = room_id and r.status = 'active' and r.expires_at > now()
  )
);

drop policy if exists "watch_room_signals_read" on public.aseel_watch_room_signals;
create policy "watch_room_signals_read" on public.aseel_watch_room_signals for select to authenticated
using (target_user_id = auth.uid() and public.aseel_is_watch_room_member(room_id, auth.uid()));

drop policy if exists "watch_room_signals_send" on public.aseel_watch_room_signals;
create policy "watch_room_signals_send" on public.aseel_watch_room_signals for insert to authenticated
with check (sender_user_id = auth.uid() and public.aseel_is_watch_room_member(room_id, auth.uid()));


create or replace function public.aseel_create_watch_room(p_title text, p_item_type text, p_item_id text, p_item_title text)
returns table(room_id uuid, invite_code text)
language plpgsql security definer set search_path=public,extensions
as $$
declare v_code text; v_room_id uuid;
begin
  if auth.uid() is null then raise exception 'authentication required'; end if;
  if p_item_type not in ('movie','series','episode','channel') then raise exception 'invalid content type'; end if;
  v_code := upper(substr(encode(gen_random_bytes(8),'hex'),1,8));
  insert into public.aseel_watch_rooms(host_user_id,invite_code_hash,title,item_type,item_id,item_title)
  values(auth.uid(),encode(digest(v_code,'sha256'),'hex'),coalesce(nullif(trim(p_title),''),'جلسة مشاهدة'),p_item_type,p_item_id,p_item_title)
  returning id into v_room_id;
  insert into public.aseel_watch_room_members(room_id,user_id,is_host) values(v_room_id,auth.uid(),true);
  return query select v_room_id,v_code;
end $$;

create or replace function public.aseel_join_watch_room(p_invite_code text)
returns uuid
language plpgsql security definer set search_path=public,extensions
as $$
declare v_room_id uuid; v_member_count integer;
begin
  if auth.uid() is null then raise exception 'authentication required'; end if;
  select r.id into v_room_id from public.aseel_watch_rooms r
   where r.invite_code_hash=encode(digest(upper(trim(p_invite_code)),'sha256'),'hex')
     and r.status='active' and r.expires_at>now();
  if v_room_id is null then raise exception 'invalid or expired invitation'; end if;
  select count(*) into v_member_count from public.aseel_watch_room_members where room_id=v_room_id;
  if v_member_count >= 12 and not exists(select 1 from public.aseel_watch_room_members where room_id=v_room_id and user_id=auth.uid()) then
    raise exception 'watch room is full';
  end if;
  insert into public.aseel_watch_room_members(room_id,user_id) values(v_room_id,auth.uid())
  on conflict(room_id,user_id) do update set last_seen_at=now();
  return v_room_id;
end $$;

create or replace function public.aseel_update_watch_room_state(p_room_id uuid,p_position_ms bigint,p_is_playing boolean,p_playback_rate numeric default 1.0)
returns bigint
language plpgsql security definer set search_path=public
as $$
declare v_version bigint;
begin
  if not exists(select 1 from public.aseel_watch_room_members where room_id=p_room_id and user_id=auth.uid() and is_host) then
    raise exception 'only the host can control synchronized playback';
  end if;
  update public.aseel_watch_rooms set playback_position_ms=greatest(0,p_position_ms),is_playing=p_is_playing,
    playback_rate=least(2.0,greatest(0.5,p_playback_rate)),state_version=state_version+1
   where id=p_room_id and status='active' returning state_version into v_version;
  return v_version;
end $$;
grant execute on function public.aseel_create_watch_room(text,text,text,text) to authenticated;
grant execute on function public.aseel_join_watch_room(text) to authenticated;
grant execute on function public.aseel_update_watch_room_state(uuid,bigint,boolean,numeric) to authenticated;

do $$ begin alter publication supabase_realtime add table public.aseel_watch_rooms; exception when duplicate_object then null; end $$;
do $$ begin alter publication supabase_realtime add table public.aseel_watch_room_members; exception when duplicate_object then null; end $$;
do $$ begin alter publication supabase_realtime add table public.aseel_watch_room_messages; exception when duplicate_object then null; end $$;
do $$ begin alter publication supabase_realtime add table public.aseel_watch_room_signals; exception when duplicate_object then null; end $$;
