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
         case when r.status='active' and r.expires_at<=now() then 'expired' else r.status end,
         r.expires_at, (r.host_user_id = auth.uid()),
         (select count(*) from public.aseel_watch_room_members m where m.room_id=r.id)
    from public.aseel_watch_rooms r
    join public.aseel_watch_room_members mine on mine.room_id=r.id and mine.user_id=auth.uid()
   order by case when r.status='active' and r.expires_at>now() then 0 else 1 end, r.created_at desc
   limit 50;
end;
$$;
create or replace function public.aseel_watch_room_heartbeat(p_room_id uuid, p_city text default null)
returns void
language plpgsql security definer set search_path = public
as $$
begin
  update public.aseel_watch_room_members
     set is_present=true, last_seen_at=now(),
         city=case when p_city is null then null else nullif(left(trim(p_city),80),'') end
   where room_id=p_room_id and user_id=auth.uid()
     and exists(select 1 from public.aseel_watch_rooms r where r.id=p_room_id and r.status='active' and r.expires_at>now());
  if not found then raise exception 'active room membership required'; end if;
end;
$$;
