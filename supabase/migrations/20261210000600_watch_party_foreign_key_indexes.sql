-- Cover foreign keys used by deletes/joins without duplicating existing leading-column indexes.
create index if not exists aseel_watch_rooms_host_user_idx
  on public.aseel_watch_rooms(host_user_id);

create index if not exists aseel_watch_room_messages_sender_user_idx
  on public.aseel_watch_room_messages(sender_user_id);

create index if not exists aseel_watch_room_signals_sender_user_idx
  on public.aseel_watch_room_signals(sender_user_id);

create index if not exists aseel_watch_room_signals_target_user_idx
  on public.aseel_watch_room_signals(target_user_id);
