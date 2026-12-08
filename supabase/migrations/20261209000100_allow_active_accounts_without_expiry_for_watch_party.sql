-- Treat NULL expires_at as an active account with no scheduled expiry.
-- The customer account schema intentionally allows expires_at to be NULL.
create or replace function public.aseel_create_watch_room(p_title text, p_item_type text, p_item_id text, p_item_title text)
returns table(room_id uuid, invite_code text)
language plpgsql security definer set search_path=public,extensions
as $$
declare v_code text; v_room_id uuid;
begin
  if auth.uid() is null then raise exception 'authentication required'; end if;
  if not exists (
    select 1 from public.aseel_customer_accounts a
    where a.user_id=auth.uid() and a.is_active=true
      and (a.expires_at is null or a.expires_at>now())
  ) then raise exception 'active subscription required'; end if;
  if p_item_type not in ('movie','series','episode','channel') then raise exception 'invalid content type'; end if;
  if nullif(trim(p_item_id),'') is null or nullif(trim(p_item_title),'') is null then raise exception 'content selection required'; end if;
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
  insert into public.aseel_watch_room_members(room_id,user_id) values(v_room_id,auth.uid())
  on conflict(room_id,user_id) do update set last_seen_at=now();
  return v_room_id;
end $$;

grant execute on function public.aseel_create_watch_room(text,text,text,text) to authenticated;
grant execute on function public.aseel_join_watch_room(text) to authenticated;
