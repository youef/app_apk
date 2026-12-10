-- Server-side message rate limiting and active-room guard.
-- Direct REST inserts are protected even if a client bypasses the app UI.

create index if not exists aseel_watch_room_messages_sender_recent_idx
  on public.aseel_watch_room_messages(room_id, sender_user_id, created_at desc);

create or replace function public.aseel_watch_room_message_guard()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_recent_count integer;
begin
  if auth.uid() is null or new.sender_user_id <> auth.uid() then
    raise exception 'authenticated sender required';
  end if;

  if not exists (
    select 1
      from public.aseel_watch_room_members m
      join public.aseel_watch_rooms r on r.id = m.room_id
     where m.room_id = new.room_id
       and m.user_id = auth.uid()
       and r.status = 'active'
       and r.expires_at > now()
  ) then
    raise exception 'active room membership required';
  end if;

  -- Serialize sends per account so concurrent requests cannot evade the limit.
  perform pg_advisory_xact_lock(hashtext(auth.uid()::text));

  select count(*) into v_recent_count
    from public.aseel_watch_room_messages m
   where m.room_id = new.room_id
     and m.sender_user_id = auth.uid()
     and m.created_at > now() - interval '10 seconds';

  if v_recent_count >= 6 then
    raise exception 'message rate limit exceeded; wait before sending again';
  end if;

  new.body := left(trim(new.body), 1200);
  if length(new.body) = 0 then raise exception 'message cannot be empty'; end if;
  -- Ignore client-supplied timestamps so the rolling limit cannot be bypassed.
  new.created_at := now();
  return new;
end;
$$;

drop trigger if exists aseel_watch_room_message_guard_trigger on public.aseel_watch_room_messages;
create trigger aseel_watch_room_message_guard_trigger
before insert on public.aseel_watch_room_messages
for each row execute function public.aseel_watch_room_message_guard();

revoke all on function public.aseel_watch_room_message_guard() from public, anon, authenticated;
