alter table public.aseel_watch_room_members
  add column if not exists is_present boolean not null default true,
  add column if not exists city text;

create index if not exists aseel_watch_room_members_user_presence_idx
  on public.aseel_watch_room_members(user_id, is_present, last_seen_at desc);

create or replace function public.aseel_watch_my_rooms()
returns table (
  id uuid, host_user_id uuid, title text, item_type text, item_id text,
  item_title text, playback_position_ms bigint, is_playing boolean,
  playback_rate numeric, state_version bigint, status text,
  expires_at timestamptz, is_host boolean, member_count bigint
)
language plpgsql security definer set search_path = public
as $$
begin
  if auth.uid() is null then raise exception 'authentication required'; end if;
  return query
  select r.id, r.host_user_id, r.title, r.item_type, r.item_id, r.item_title,
         r.playback_position_ms, r.is_playing, r.playback_rate, r.state_version,
         r.status, r.expires_at, (r.host_user_id = auth.uid()),
         (select count(*) from public.aseel_watch_room_members m where m.room_id=r.id)
    from public.aseel_watch_rooms r
    join public.aseel_watch_room_members mine on mine.room_id=r.id and mine.user_id=auth.uid()
   order by case when r.status='active' and r.expires_at>now() then 0 else 1 end, r.created_at desc
   limit 50;
end;
$$;

create or replace function public.aseel_watch_room_people(p_room_id uuid)
returns table (
  user_id uuid, display_name text, city text, is_host boolean,
  is_present boolean, last_seen_at timestamptz
)
language plpgsql security definer set search_path = public
as $$
begin
  if auth.uid() is null or not exists (
    select 1 from public.aseel_watch_room_members m
    where m.room_id=p_room_id and m.user_id=auth.uid()
  ) then raise exception 'room membership required'; end if;
  return query
  select m.user_id,
         coalesce(nullif(a.username,''), 'مشاهد'),
         m.city, m.is_host,
         (m.is_present and m.last_seen_at > now() - interval '75 seconds'),
         m.last_seen_at
    from public.aseel_watch_room_members m
    left join public.aseel_customer_accounts a on a.user_id=m.user_id
   where m.room_id=p_room_id
   order by m.is_host desc, m.joined_at asc;
end;
$$;

create or replace function public.aseel_watch_room_heartbeat(p_room_id uuid, p_city text default null)
returns void
language plpgsql security definer set search_path = public
as $$
begin
  update public.aseel_watch_room_members
     set is_present=true, last_seen_at=now(),
         city=coalesce(nullif(left(trim(p_city),80),''), city)
   where room_id=p_room_id and user_id=auth.uid()
     and exists(select 1 from public.aseel_watch_rooms r where r.id=p_room_id and r.status='active' and r.expires_at>now());
  if not found then raise exception 'active room membership required'; end if;
end;
$$;

create or replace function public.aseel_watch_room_leave(p_room_id uuid)
returns void
language plpgsql security definer set search_path = public
as $$
begin
  update public.aseel_watch_room_members
     set is_present=false, last_seen_at=now()
   where room_id=p_room_id and user_id=auth.uid();
  if not found then raise exception 'room membership required'; end if;
end;
$$;

create or replace function public.aseel_watch_room_resume(p_room_id uuid)
returns void
language plpgsql security definer set search_path = public
as $$
begin
  update public.aseel_watch_room_members
     set is_present=true, last_seen_at=now()
   where room_id=p_room_id and user_id=auth.uid()
     and exists(select 1 from public.aseel_watch_rooms r where r.id=p_room_id and r.status='active' and r.expires_at>now());
  if not found then raise exception 'room is no longer active or membership missing'; end if;
end;
$$;

create or replace function public.aseel_watch_room_close(p_room_id uuid)
returns void
language plpgsql security definer set search_path = public
as $$
begin
  update public.aseel_watch_rooms
     set status='ended', is_playing=false, state_version=state_version+1
   where id=p_room_id and host_user_id=auth.uid() and status='active';
  if not found then raise exception 'only the host can end an active room'; end if;
  update public.aseel_watch_room_members set is_present=false, last_seen_at=now()
   where room_id=p_room_id;
end;
$$;

create or replace function public.aseel_join_watch_room(p_invite_code text)
returns uuid
language plpgsql security definer set search_path = public, extensions
as $$
declare v_room_id uuid; v_member_count integer;
begin
  if auth.uid() is null then raise exception 'authentication required'; end if;
  if not exists (
    select 1 from public.aseel_customer_accounts a
    where a.user_id=auth.uid() and a.is_active=true
      and (a.expires_at is null or a.expires_at>now())
  ) then raise exception 'active subscription required'; end if;
  select r.id into v_room_id from public.aseel_watch_rooms r
   where r.invite_code_hash=encode(digest(upper(trim(p_invite_code)),'sha256'),'hex')
     and r.status='active' and r.expires_at>now();
  if v_room_id is null then raise exception 'invalid or expired invitation'; end if;
  select count(*) into v_member_count from public.aseel_watch_room_members where room_id=v_room_id;
  if v_member_count >= 12 and not exists(select 1 from public.aseel_watch_room_members where room_id=v_room_id and user_id=auth.uid()) then
    raise exception 'watch room is full'; end if;
  insert into public.aseel_watch_room_members(room_id,user_id,is_present,last_seen_at)
  values(v_room_id,auth.uid(),true,now())
  on conflict(room_id,user_id) do update set last_seen_at=now(), is_present=true;
  return v_room_id;
end;
$$;

revoke all on function public.aseel_watch_my_rooms() from public, anon;
revoke all on function public.aseel_watch_room_people(uuid) from public, anon;
revoke all on function public.aseel_watch_room_heartbeat(uuid,text) from public, anon;
revoke all on function public.aseel_watch_room_leave(uuid) from public, anon;
revoke all on function public.aseel_watch_room_resume(uuid) from public, anon;
revoke all on function public.aseel_watch_room_close(uuid) from public, anon;
grant execute on function public.aseel_watch_my_rooms() to authenticated;
grant execute on function public.aseel_watch_room_people(uuid) to authenticated;
grant execute on function public.aseel_watch_room_heartbeat(uuid,text) to authenticated;
grant execute on function public.aseel_watch_room_leave(uuid) to authenticated;
grant execute on function public.aseel_watch_room_resume(uuid) to authenticated;
grant execute on function public.aseel_watch_room_close(uuid) to authenticated;
