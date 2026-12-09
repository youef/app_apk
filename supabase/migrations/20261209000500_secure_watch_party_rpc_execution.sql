revoke all on function public.aseel_create_watch_room(text,text,text,text) from public, anon;
revoke all on function public.aseel_join_watch_room(text) from public, anon;
revoke all on function public.aseel_update_watch_room_state(uuid,bigint,boolean,numeric) from public, anon;
revoke all on function public.aseel_is_watch_room_member(uuid,uuid) from public, anon;
grant execute on function public.aseel_create_watch_room(text,text,text,text) to authenticated;
grant execute on function public.aseel_join_watch_room(text) to authenticated;
grant execute on function public.aseel_update_watch_room_state(uuid,bigint,boolean,numeric) to authenticated;
grant execute on function public.aseel_is_watch_room_member(uuid,uuid) to authenticated;
