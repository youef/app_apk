-- Allow the host or an appointed moderator to change the shared media item.
-- Series are selected through a playable episode so every participant gets a stream URL.

create or replace function public.aseel_watch_room_set_content(
  p_room_id uuid,
  p_item_type text,
  p_item_id text,
  p_item_title text
)
returns bigint
language plpgsql
security definer
set search_path = public
as $set_content$
declare
  v_version bigint;
begin
  if auth.uid() is null then
    raise exception 'authentication required';
  end if;

  if p_item_type not in ('movie', 'episode', 'channel') then
    raise exception 'unsupported watch-party content type';
  end if;

  if nullif(trim(p_item_id), '') is null or nullif(trim(p_item_title), '') is null then
    raise exception 'content selection is incomplete';
  end if;

  if length(p_item_id) > 128 or length(p_item_title) > 240 then
    raise exception 'content selection is too long';
  end if;

  update public.aseel_watch_rooms r
     set item_type = p_item_type,
         item_id = trim(p_item_id),
         item_title = trim(p_item_title),
         playback_position_ms = 0,
         is_playing = false,
         state_version = state_version + 1
   where r.id = p_room_id
     and r.status = 'active'
     and r.expires_at > now()
     and exists (
       select 1
         from public.aseel_watch_room_members m
        where m.room_id = r.id
          and m.user_id = auth.uid()
          and (m.is_host or m.is_moderator)
     )
  returning r.state_version into v_version;

  if v_version is null then
    raise exception 'only the host or a moderator can change content in an active room';
  end if;

  return v_version;
end;
$set_content$;

revoke all on function public.aseel_watch_room_set_content(uuid, text, text, text) from public, anon;
grant execute on function public.aseel_watch_room_set_content(uuid, text, text, text) to authenticated;
