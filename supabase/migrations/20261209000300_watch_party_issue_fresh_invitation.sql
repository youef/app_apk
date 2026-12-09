create or replace function public.aseel_watch_room_issue_invite(p_room_id uuid)
returns text
language plpgsql security definer set search_path = public, extensions
as $$
declare v_code text;
begin
  if auth.uid() is null then raise exception 'authentication required'; end if;
  if not exists(select 1 from public.aseel_watch_rooms where id=p_room_id and host_user_id=auth.uid() and status='active' and expires_at>now()) then
    raise exception 'only the host can invite to an active room';
  end if;
  v_code := upper(substr(encode(gen_random_bytes(8),'hex'),1,8));
  update public.aseel_watch_rooms set invite_code_hash=encode(digest(v_code,'sha256'),'hex') where id=p_room_id;
  return v_code;
end;
$$;
revoke all on function public.aseel_watch_room_issue_invite(uuid) from public, anon;
grant execute on function public.aseel_watch_room_issue_invite(uuid) to authenticated;
