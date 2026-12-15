-- Host-controlled room permissions, admission, moderation and shared moments.
-- Source migration only: reconcile and apply through the normal Supabase release process.

alter table public.aseel_watch_rooms
  add column if not exists playback_control_mode text not null default 'host_and_moderators'
    check (playback_control_mode in ('host_only', 'host_and_moderators', 'all_members')),
  add column if not exists content_control_mode text not null default 'host_and_moderators'
    check (content_control_mode in ('host_only', 'host_and_moderators', 'all_members')),
  add column if not exists is_locked boolean not null default false,
  add column if not exists requires_approval boolean not null default false;

alter table public.aseel_watch_room_members
  add column if not exists chat_muted_until timestamptz;

alter table public.aseel_watch_room_messages
  add column if not exists playback_position_ms bigint check (playback_position_ms >= 0);

create table if not exists public.aseel_watch_room_join_requests (
  room_id uuid not null references public.aseel_watch_rooms(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  status text not null default 'pending' check (status in ('pending', 'approved', 'rejected')),
  requested_at timestamptz not null default now(),
  reviewed_at timestamptz,
  primary key (room_id, user_id)
);

create index if not exists aseel_watch_room_join_requests_pending_idx
  on public.aseel_watch_room_join_requests(room_id, requested_at)
  where status = 'pending';

create table if not exists public.aseel_watch_room_bans (
  room_id uuid not null references public.aseel_watch_rooms(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  banned_by uuid not null references auth.users(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (room_id, user_id)
);

create table if not exists public.aseel_watch_room_reports (
  id uuid primary key default gen_random_uuid(),
  room_id uuid not null references public.aseel_watch_rooms(id) on delete cascade,
  reporter_user_id uuid not null references auth.users(id) on delete cascade,
  target_user_id uuid not null references auth.users(id) on delete cascade,
  category text not null check (category in ('harassment', 'spam', 'inappropriate', 'other')),
  details text not null default '' check (length(details) <= 280),
  status text not null default 'open' check (status in ('open', 'reviewed', 'actioned', 'dismissed')),
  created_at timestamptz not null default now(),
  reviewed_by uuid references auth.users(id) on delete set null,
  reviewed_at timestamptz,
  check (reporter_user_id <> target_user_id)
);

create index if not exists aseel_watch_room_reports_open_idx
  on public.aseel_watch_room_reports(room_id, created_at desc)
  where status = 'open';

create table if not exists public.aseel_watch_room_moments (
  id uuid primary key default gen_random_uuid(),
  room_id uuid not null references public.aseel_watch_rooms(id) on delete cascade,
  created_by uuid not null references auth.users(id) on delete cascade,
  position_ms bigint not null check (position_ms >= 0),
  note text not null default '' check (length(note) <= 280),
  created_at timestamptz not null default now()
);

create index if not exists aseel_watch_room_moments_room_idx
  on public.aseel_watch_room_moments(room_id, created_at desc);

drop function if exists public.aseel_watch_room_people(uuid);
create function public.aseel_watch_room_people(p_room_id uuid)
returns table (
  user_id uuid,
  display_name text,
  city text,
  is_host boolean,
  is_moderator boolean,
  is_present boolean,
  last_seen_at timestamptz,
  chat_muted_until timestamptz
)
language plpgsql
security definer
set search_path = public
as $people$
begin
  if auth.uid() is null or not exists (
    select 1 from public.aseel_watch_room_members m
    where m.room_id = p_room_id and m.user_id = auth.uid()
  ) then raise exception 'room membership required'; end if;

  return query
  select m.user_id,
         coalesce(nullif(a.username, ''), 'مشاهد'),
         coalesce(d.city, m.city),
         m.is_host,
         m.is_moderator,
         (
           coalesce(d.is_present, (m.is_present and m.last_seen_at > now() - interval '75 seconds'))
           and r.status = 'active' and r.expires_at > now()
         ),
         coalesce(d.last_seen_at, m.last_seen_at),
         m.chat_muted_until
    from public.aseel_watch_room_members m
    join public.aseel_watch_rooms r on r.id = m.room_id
    left join public.aseel_customer_accounts a on a.user_id = m.user_id
    left join lateral (
      select
        bool_or(x.is_present and x.last_seen_at > now() - interval '75 seconds') as is_present,
        (array_agg(x.city order by x.last_seen_at desc) filter (where x.city is not null))[1] as city,
        max(x.last_seen_at) as last_seen_at
      from public.aseel_watch_room_devices x
      where x.room_id = m.room_id and x.user_id = m.user_id
    ) d on true
   where m.room_id = p_room_id
   order by m.is_host desc, m.is_moderator desc, m.joined_at asc;
end;
$people$;

alter table public.aseel_watch_room_join_requests enable row level security;
alter table public.aseel_watch_room_bans enable row level security;
alter table public.aseel_watch_room_reports enable row level security;
alter table public.aseel_watch_room_moments enable row level security;

revoke all on table public.aseel_watch_room_join_requests from public, anon, authenticated;
revoke all on table public.aseel_watch_room_bans from public, anon, authenticated;
revoke all on table public.aseel_watch_room_reports from public, anon, authenticated;
revoke all on table public.aseel_watch_room_moments from public, anon, authenticated;

create or replace function public.aseel_watch_room_update_policy(
  p_room_id uuid,
  p_playback_control_mode text,
  p_content_control_mode text,
  p_is_locked boolean,
  p_requires_approval boolean
)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  if auth.uid() is null then raise exception 'authentication required'; end if;
  if p_playback_control_mode not in ('host_only', 'host_and_moderators', 'all_members')
     or p_content_control_mode not in ('host_only', 'host_and_moderators', 'all_members') then
    raise exception 'invalid room permission mode';
  end if;

  update public.aseel_watch_rooms
     set playback_control_mode = p_playback_control_mode,
         content_control_mode = p_content_control_mode,
         is_locked = coalesce(p_is_locked, false),
         requires_approval = coalesce(p_requires_approval, false)
   where id = p_room_id
     and host_user_id = auth.uid()
     and status = 'active'
     and expires_at > now();

  if not found then raise exception 'only the host can update an active room'; end if;
end;
$$;

create or replace function public.aseel_watch_room_request_join(p_invite_code text)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_room_id uuid;
  v_locked boolean;
  v_requires_approval boolean;
  v_member_count integer;
  v_code_hash text := encode(digest(upper(trim(p_invite_code)), 'sha256'), 'hex');
begin
  if auth.uid() is null then raise exception 'authentication required'; end if;
  if not exists (
    select 1 from public.aseel_customer_accounts a
    where a.user_id = auth.uid() and a.is_active = true
      and (a.expires_at is null or a.expires_at > now())
  ) then raise exception 'active subscription required'; end if;

  select r.id, r.is_locked, r.requires_approval
    into v_room_id, v_locked, v_requires_approval
    from public.aseel_watch_rooms r
   where r.status = 'active'
     and r.expires_at > now()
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
  if exists (
    select 1 from public.aseel_watch_room_bans b
    where b.room_id = v_room_id and b.user_id = auth.uid()
  ) then raise exception 'you are blocked from this watch room'; end if;
  if exists (
    select 1 from public.aseel_watch_room_members m
    where m.room_id = v_room_id and m.user_id = auth.uid()
  ) then
    return jsonb_build_object('room_id', v_room_id, 'status', 'member');
  end if;
  if v_locked then raise exception 'watch room is locked'; end if;

  select count(*) into v_member_count
    from public.aseel_watch_room_members m
   where m.room_id = v_room_id;
  if v_member_count >= 12 then raise exception 'watch room is full'; end if;

  if v_requires_approval then
    insert into public.aseel_watch_room_join_requests(room_id, user_id, status, requested_at, reviewed_at)
    values (v_room_id, auth.uid(), 'pending', now(), null)
    on conflict (room_id, user_id) do update
      set status = 'pending', requested_at = now(), reviewed_at = null;
    return jsonb_build_object('room_id', v_room_id, 'status', 'pending');
  end if;

  insert into public.aseel_watch_room_members(room_id, user_id, is_present, last_seen_at)
  values (v_room_id, auth.uid(), true, now())
  on conflict (room_id, user_id) do update
    set is_present = true, last_seen_at = now();
  update public.aseel_watch_room_join_requests
     set status = 'approved', reviewed_at = now()
   where room_id = v_room_id and user_id = auth.uid() and status = 'pending';
  return jsonb_build_object('room_id', v_room_id, 'status', 'joined');
end;
$$;

create or replace function public.aseel_join_watch_room(p_invite_code text)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_result jsonb;
begin
  v_result := public.aseel_watch_room_request_join(p_invite_code);
  if v_result ->> 'status' = 'pending' then
    raise exception 'host approval is required; update the app to request access';
  end if;
  return (v_result ->> 'room_id')::uuid;
end;
$$;

create or replace function public.aseel_watch_room_join_request_status(p_room_id uuid)
returns text
language plpgsql
security definer
set search_path = public
as $$
declare
  v_status text;
begin
  if auth.uid() is null then raise exception 'authentication required'; end if;
  if exists (
    select 1 from public.aseel_watch_room_members m
    where m.room_id = p_room_id and m.user_id = auth.uid()
  ) then return 'approved'; end if;

  select q.status into v_status
    from public.aseel_watch_room_join_requests q
   where q.room_id = p_room_id and q.user_id = auth.uid();
  return coalesce(v_status, 'not_found');
end;
$$;

create or replace function public.aseel_watch_room_join_requests(p_room_id uuid)
returns table(user_id uuid, display_name text, requested_at timestamptz)
language plpgsql
security definer
set search_path = public
as $$
begin
  if auth.uid() is null or not exists (
    select 1 from public.aseel_watch_room_members m
    where m.room_id = p_room_id and m.user_id = auth.uid() and m.is_host
  ) then raise exception 'host role required'; end if;

  return query
  select q.user_id, coalesce(nullif(a.username, ''), 'مشاهد'), q.requested_at
    from public.aseel_watch_room_join_requests q
    left join public.aseel_customer_accounts a on a.user_id = q.user_id
   where q.room_id = p_room_id and q.status = 'pending'
   order by q.requested_at asc;
end;
$$;

create or replace function public.aseel_watch_room_decide_join(
  p_room_id uuid,
  p_user_id uuid,
  p_approve boolean
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_member_count integer;
  v_locked boolean;
begin
  if auth.uid() is null then raise exception 'authentication required'; end if;
  select r.is_locked into v_locked
    from public.aseel_watch_rooms r
   where r.id = p_room_id and r.host_user_id = auth.uid()
     and r.status = 'active' and r.expires_at > now()
   for update;
  if not found then raise exception 'only the host can approve members in an active room'; end if;

  perform 1 from public.aseel_watch_room_join_requests q
   where q.room_id = p_room_id and q.user_id = p_user_id and q.status = 'pending'
   for update;
  if not found then raise exception 'pending join request not found'; end if;

  if p_approve then
    if v_locked then raise exception 'unlock the room before approving new members'; end if;
    if exists (
      select 1 from public.aseel_watch_room_bans b
      where b.room_id = p_room_id and b.user_id = p_user_id
    ) then raise exception 'this user is blocked from the room'; end if;
    if not exists (
      select 1 from public.aseel_customer_accounts a
      where a.user_id = p_user_id and a.is_active = true
        and (a.expires_at is null or a.expires_at > now())
    ) then raise exception 'member no longer has an active subscription'; end if;

    select count(*) into v_member_count
      from public.aseel_watch_room_members m
     where m.room_id = p_room_id;
    if v_member_count >= 12 then raise exception 'watch room is full'; end if;

    insert into public.aseel_watch_room_members(room_id, user_id, is_present, last_seen_at)
    values (p_room_id, p_user_id, true, now())
    on conflict (room_id, user_id) do update
      set is_present = true, last_seen_at = now();
  end if;

  update public.aseel_watch_room_join_requests
     set status = case when p_approve then 'approved' else 'rejected' end,
         reviewed_at = now()
   where room_id = p_room_id and user_id = p_user_id;
end;
$$;

create or replace function public.aseel_watch_room_rotate_invites(p_room_id uuid)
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
  if v_expires_at is null then raise exception 'only the host can rotate an active room invitation'; end if;

  update public.aseel_watch_room_invites
     set revoked_at = now()
   where room_id = p_room_id and revoked_at is null;

  v_code := upper(substr(encode(gen_random_bytes(8), 'hex'), 1, 8));
  update public.aseel_watch_rooms
     set invite_code_hash = encode(digest(v_code, 'sha256'), 'hex')
   where id = p_room_id;
  insert into public.aseel_watch_room_invites
    (room_id, invite_code_hash, created_by, expires_at)
  values
    (p_room_id, encode(digest(v_code, 'sha256'), 'hex'), auth.uid(), v_expires_at);
  return v_code;
end;
$$;

create or replace function public.aseel_watch_room_mute_member(
  p_room_id uuid,
  p_user_id uuid,
  p_duration_seconds integer
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_actor_is_host boolean;
  v_target_is_host boolean;
  v_target_is_moderator boolean;
begin
  if auth.uid() is null then raise exception 'authentication required'; end if;
  if p_duration_seconds not between 0 and 86400 then raise exception 'mute duration must be between 0 and 86400 seconds'; end if;

  select mine.is_host into v_actor_is_host
    from public.aseel_watch_room_members mine
    join public.aseel_watch_rooms r on r.id = mine.room_id
   where mine.room_id = p_room_id and mine.user_id = auth.uid()
     and (mine.is_host or mine.is_moderator)
     and r.status = 'active' and r.expires_at > now();
  if not found then raise exception 'host or moderator role required'; end if;

  select target.is_host, target.is_moderator
    into v_target_is_host, v_target_is_moderator
    from public.aseel_watch_room_members target
   where target.room_id = p_room_id and target.user_id = p_user_id;
  if not found or v_target_is_host then raise exception 'target must be a non-host room member'; end if;
  if not v_actor_is_host and v_target_is_moderator then
    raise exception 'moderators cannot mute another moderator';
  end if;

  update public.aseel_watch_room_members
     set chat_muted_until = case
       when p_duration_seconds = 0 then null
       else now() + make_interval(secs => p_duration_seconds)
     end
   where room_id = p_room_id and user_id = p_user_id;
end;
$$;

create or replace function public.aseel_watch_room_ban_member(p_room_id uuid, p_user_id uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  if auth.uid() is null then raise exception 'authentication required'; end if;
  if p_user_id = auth.uid() then raise exception 'you cannot block yourself'; end if;
  if not exists (
    select 1 from public.aseel_watch_room_members m
    join public.aseel_watch_rooms r on r.id = m.room_id
    where m.room_id = p_room_id and m.user_id = auth.uid() and m.is_host
      and r.status = 'active' and r.expires_at > now()
  ) then raise exception 'only the host can block a room member'; end if;
  if not exists (
    select 1 from public.aseel_watch_room_members m
    where m.room_id = p_room_id and m.user_id = p_user_id and not m.is_host
  ) then raise exception 'target must be a non-host room member'; end if;

  insert into public.aseel_watch_room_bans(room_id, user_id, banned_by)
  values (p_room_id, p_user_id, auth.uid())
  on conflict (room_id, user_id) do update set banned_by = excluded.banned_by, created_at = now();

  delete from public.aseel_watch_room_members
   where room_id = p_room_id and user_id = p_user_id;
  update public.aseel_watch_room_join_requests
     set status = 'rejected', reviewed_at = now()
   where room_id = p_room_id and user_id = p_user_id and status = 'pending';
end;
$$;

create or replace function public.aseel_watch_room_report_member(
  p_room_id uuid,
  p_target_user_id uuid,
  p_category text,
  p_details text default ''
)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_report_id uuid;
  v_recent_count integer;
begin
  if auth.uid() is null then raise exception 'authentication required'; end if;
  if p_category not in ('harassment', 'spam', 'inappropriate', 'other') then raise exception 'invalid report category'; end if;
  if p_target_user_id = auth.uid() then raise exception 'you cannot report yourself'; end if;
  if length(coalesce(p_details, '')) > 280 then raise exception 'report details are too long'; end if;
  if not exists (
    select 1 from public.aseel_watch_room_members m
    join public.aseel_watch_rooms r on r.id = m.room_id
    where m.room_id = p_room_id and m.user_id = auth.uid()
      and r.status = 'active' and r.expires_at > now()
  ) or not exists (
    select 1 from public.aseel_watch_room_members m
    where m.room_id = p_room_id and m.user_id = p_target_user_id
  ) then raise exception 'both reporter and target must be room members'; end if;

  perform pg_advisory_xact_lock(hashtext(auth.uid()::text));
  select count(*) into v_recent_count
    from public.aseel_watch_room_reports r
   where r.reporter_user_id = auth.uid()
     and r.created_at > now() - interval '10 minutes';
  if v_recent_count >= 5 then raise exception 'report rate limit exceeded'; end if;

  insert into public.aseel_watch_room_reports
    (room_id, reporter_user_id, target_user_id, category, details)
  values
    (p_room_id, auth.uid(), p_target_user_id, p_category, left(trim(coalesce(p_details, '')), 280))
  returning id into v_report_id;
  return v_report_id;
end;
$$;

create or replace function public.aseel_watch_room_reports(p_room_id uuid)
returns table(
  id uuid,
  reporter_user_id uuid,
  reporter_name text,
  target_user_id uuid,
  target_name text,
  category text,
  details text,
  status text,
  created_at timestamptz
)
language plpgsql
security definer
set search_path = public
as $$
begin
  if auth.uid() is null or not exists (
    select 1 from public.aseel_watch_room_members m
    where m.room_id = p_room_id and m.user_id = auth.uid()
      and (m.is_host or m.is_moderator)
  ) then raise exception 'room moderator role required'; end if;

  return query
  select r.id, r.reporter_user_id,
         coalesce(nullif(reporter.username, ''), 'مشاهد'),
         r.target_user_id, coalesce(nullif(target.username, ''), 'مشاهد'),
         r.category, r.details, r.status, r.created_at
    from public.aseel_watch_room_reports r
    left join public.aseel_customer_accounts reporter on reporter.user_id = r.reporter_user_id
    left join public.aseel_customer_accounts target on target.user_id = r.target_user_id
   where r.room_id = p_room_id
   order by case when r.status = 'open' then 0 else 1 end, r.created_at desc
   limit 50;
end;
$$;

create or replace function public.aseel_watch_room_review_report(p_report_id uuid, p_status text)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  if auth.uid() is null then raise exception 'authentication required'; end if;
  if p_status not in ('reviewed', 'actioned', 'dismissed') then raise exception 'invalid report status'; end if;
  update public.aseel_watch_room_reports r
     set status = p_status, reviewed_by = auth.uid(), reviewed_at = now()
   where r.id = p_report_id
     and exists (
       select 1 from public.aseel_watch_room_members m
       where m.room_id = r.room_id and m.user_id = auth.uid()
         and (m.is_host or m.is_moderator)
     );
  if not found then raise exception 'room moderator role required or report not found'; end if;
end;
$$;

create or replace function public.aseel_watch_room_add_moment(
  p_room_id uuid,
  p_position_ms bigint,
  p_note text default ''
)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_moment_id uuid;
  v_recent_count integer;
begin
  if auth.uid() is null then raise exception 'authentication required'; end if;
  if p_position_ms < 0 or length(coalesce(p_note, '')) > 280 then raise exception 'invalid moment'; end if;
  if not exists (
    select 1 from public.aseel_watch_room_members m
    join public.aseel_watch_rooms r on r.id = m.room_id
    where m.room_id = p_room_id and m.user_id = auth.uid()
      and r.status = 'active' and r.expires_at > now()
  ) then raise exception 'active room membership required'; end if;

  perform pg_advisory_xact_lock(hashtext(auth.uid()::text));
  select count(*) into v_recent_count
    from public.aseel_watch_room_moments m
   where m.room_id = p_room_id and m.created_by = auth.uid()
     and m.created_at > now() - interval '1 minute';
  if v_recent_count >= 5 then raise exception 'moment rate limit exceeded'; end if;

  insert into public.aseel_watch_room_moments(room_id, created_by, position_ms, note)
  values (p_room_id, auth.uid(), p_position_ms, left(trim(coalesce(p_note, '')), 280))
  returning id into v_moment_id;
  return v_moment_id;
end;
$$;

create or replace function public.aseel_watch_room_moments(p_room_id uuid)
returns table(
  id uuid,
  created_by uuid,
  display_name text,
  position_ms bigint,
  note text,
  created_at timestamptz
)
language plpgsql
security definer
set search_path = public
as $$
begin
  if auth.uid() is null or not exists (
    select 1 from public.aseel_watch_room_members m
    where m.room_id = p_room_id and m.user_id = auth.uid()
  ) then raise exception 'room membership required'; end if;

  return query
  select moment.id, moment.created_by, coalesce(nullif(a.username, ''), 'مشاهد'),
         moment.position_ms, moment.note, moment.created_at
    from public.aseel_watch_room_moments moment
    left join public.aseel_customer_accounts a on a.user_id = moment.created_by
   where moment.room_id = p_room_id
   order by moment.position_ms asc, moment.created_at asc
   limit 200;
end;
$$;

create or replace function public.aseel_watch_room_delete_moment(p_moment_id uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  if auth.uid() is null then raise exception 'authentication required'; end if;
  delete from public.aseel_watch_room_moments moment
   where moment.id = p_moment_id
     and (
       moment.created_by = auth.uid()
       or exists (
         select 1 from public.aseel_watch_room_members m
         where m.room_id = moment.room_id and m.user_id = auth.uid() and m.is_host
       )
     );
  if not found then raise exception 'only the author or host can remove this moment'; end if;
end;
$$;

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
as $$
declare
  v_version bigint;
begin
  if auth.uid() is null then raise exception 'authentication required'; end if;
  if p_item_type not in ('movie', 'episode', 'channel') then raise exception 'unsupported watch-party content type'; end if;
  if nullif(trim(p_item_id), '') is null or nullif(trim(p_item_title), '') is null then
    raise exception 'content selection is incomplete';
  end if;
  if length(p_item_id) > 128 or length(p_item_title) > 240 then raise exception 'content selection is too long'; end if;

  update public.aseel_watch_rooms r
     set item_type = p_item_type,
         item_id = trim(p_item_id),
         item_title = trim(p_item_title),
         playback_position_ms = 0,
         is_playing = false,
         state_version = state_version + 1
   where r.id = p_room_id and r.status = 'active' and r.expires_at > now()
     and exists (
       select 1 from public.aseel_watch_room_members m
        where m.room_id = r.id and m.user_id = auth.uid()
          and (
            m.is_host
            or (r.content_control_mode = 'host_and_moderators' and m.is_moderator)
            or r.content_control_mode = 'all_members'
          )
     )
  returning r.state_version into v_version;
  if v_version is null then raise exception 'room content permission required'; end if;
  return v_version;
end;
$$;

create or replace function public.aseel_update_watch_room_state(
  p_room_id uuid,
  p_position_ms bigint,
  p_is_playing boolean,
  p_playback_rate numeric,
  p_device_id text
)
returns bigint
language plpgsql
security definer
set search_path = public
as $$
declare
  v_version bigint;
  v_device_id text := coalesce(nullif(trim(p_device_id), ''), 'legacy');
begin
  if auth.uid() is null or not exists (
    select 1 from public.aseel_watch_room_members m
    join public.aseel_watch_rooms r on r.id = m.room_id
    where m.room_id = p_room_id and m.user_id = auth.uid()
      and r.status = 'active' and r.expires_at > now()
      and (
        m.is_host
        or (r.playback_control_mode = 'host_and_moderators' and m.is_moderator)
        or r.playback_control_mode = 'all_members'
      )
  ) then raise exception 'playback control permission required'; end if;
  if length(v_device_id) > 128 then raise exception 'invalid device identifier'; end if;

  update public.aseel_watch_rooms
     set playback_position_ms = greatest(0, p_position_ms),
         is_playing = coalesce(p_is_playing, false),
         playback_rate = least(2.0, greatest(0.5, coalesce(p_playback_rate, 1.0))),
         state_version = state_version + 1,
         playback_controller_user_id = auth.uid(),
         playback_controller_device_id = v_device_id,
         playback_controller_lease_until = now() + interval '20 seconds'
   where id = p_room_id and status = 'active' and expires_at > now()
  returning state_version into v_version;

  if v_version is null then raise exception 'watch room is no longer active'; end if;
  return v_version;
end;
$$;

create or replace function public.aseel_update_watch_room_state(
  p_room_id uuid,
  p_position_ms bigint,
  p_is_playing boolean,
  p_playback_rate numeric default 1.0
)
returns bigint
language plpgsql
security definer
set search_path = public
as $$
begin
  return public.aseel_update_watch_room_state(
    p_room_id, p_position_ms, p_is_playing, p_playback_rate, 'legacy'
  );
end;
$$;

create or replace function public.aseel_watch_room_message_guard()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_recent_count integer;
  v_reaction_count integer;
  v_muted_until timestamptz;
begin
  if auth.uid() is null or new.sender_user_id <> auth.uid() then
    raise exception 'authenticated sender required';
  end if;

  select m.chat_muted_until into v_muted_until
    from public.aseel_watch_room_members m
    join public.aseel_watch_rooms r on r.id = m.room_id
   where m.room_id = new.room_id and m.user_id = auth.uid()
     and r.status = 'active' and r.expires_at > now();
  if not found then raise exception 'active room membership required'; end if;
  if v_muted_until > now() then raise exception 'chat is muted for this account'; end if;
  if exists (
    select 1 from public.aseel_watch_room_bans b
    where b.room_id = new.room_id and b.user_id = auth.uid()
  ) then raise exception 'account is blocked from this room'; end if;

  perform pg_advisory_xact_lock(hashtext(auth.uid()::text));
  new.body := left(trim(coalesce(new.body, '')), 1200);
  if length(new.body) = 0 then raise exception 'message cannot be empty'; end if;

  select count(*) into v_recent_count
    from public.aseel_watch_room_messages m
   where m.room_id = new.room_id and m.sender_user_id = auth.uid()
     and m.created_at > now() - interval '10 seconds';
  if v_recent_count >= 6 then raise exception 'message rate limit exceeded; wait before sending again'; end if;

  if new.body in ('❤️', '😂', '🔥', '👏', '😮') then
    select count(*) into v_reaction_count
      from public.aseel_watch_room_messages m
     where m.room_id = new.room_id and m.sender_user_id = auth.uid()
       and m.body in ('❤️', '😂', '🔥', '👏', '😮')
       and m.created_at > now() - interval '5 seconds';
    if v_reaction_count >= 2 then raise exception 'reaction rate limit exceeded'; end if;
  else
    new.playback_position_ms := null;
  end if;

  new.created_at := now();
  return new;
end;
$$;

drop trigger if exists aseel_watch_room_message_guard_trigger on public.aseel_watch_room_messages;
create trigger aseel_watch_room_message_guard_trigger
before insert on public.aseel_watch_room_messages
for each row execute function public.aseel_watch_room_message_guard();

revoke all on function public.aseel_watch_room_update_policy(uuid, text, text, boolean, boolean) from public, anon;
revoke all on function public.aseel_watch_room_people(uuid) from public, anon;
revoke all on function public.aseel_watch_room_request_join(text) from public, anon;
revoke all on function public.aseel_watch_room_join_request_status(uuid) from public, anon;
revoke all on function public.aseel_watch_room_join_requests(uuid) from public, anon;
revoke all on function public.aseel_watch_room_decide_join(uuid, uuid, boolean) from public, anon;
revoke all on function public.aseel_watch_room_rotate_invites(uuid) from public, anon;
revoke all on function public.aseel_watch_room_mute_member(uuid, uuid, integer) from public, anon;
revoke all on function public.aseel_watch_room_ban_member(uuid, uuid) from public, anon;
revoke all on function public.aseel_watch_room_report_member(uuid, uuid, text, text) from public, anon;
revoke all on function public.aseel_watch_room_reports(uuid) from public, anon;
revoke all on function public.aseel_watch_room_review_report(uuid, text) from public, anon;
revoke all on function public.aseel_watch_room_add_moment(uuid, bigint, text) from public, anon;
revoke all on function public.aseel_watch_room_moments(uuid) from public, anon;
revoke all on function public.aseel_watch_room_delete_moment(uuid) from public, anon;
revoke all on function public.aseel_watch_room_set_content(uuid, text, text, text) from public, anon;
revoke all on function public.aseel_update_watch_room_state(uuid, bigint, boolean, numeric, text) from public, anon;
revoke all on function public.aseel_update_watch_room_state(uuid, bigint, boolean, numeric) from public, anon;
revoke all on function public.aseel_watch_room_message_guard() from public, anon, authenticated;
revoke all on function public.aseel_join_watch_room(text) from public, anon;

grant execute on function public.aseel_watch_room_update_policy(uuid, text, text, boolean, boolean) to authenticated;
grant execute on function public.aseel_watch_room_people(uuid) to authenticated;
grant execute on function public.aseel_watch_room_request_join(text) to authenticated;
grant execute on function public.aseel_watch_room_join_request_status(uuid) to authenticated;
grant execute on function public.aseel_watch_room_join_requests(uuid) to authenticated;
grant execute on function public.aseel_watch_room_decide_join(uuid, uuid, boolean) to authenticated;
grant execute on function public.aseel_watch_room_rotate_invites(uuid) to authenticated;
grant execute on function public.aseel_watch_room_mute_member(uuid, uuid, integer) to authenticated;
grant execute on function public.aseel_watch_room_ban_member(uuid, uuid) to authenticated;
grant execute on function public.aseel_watch_room_report_member(uuid, uuid, text, text) to authenticated;
grant execute on function public.aseel_watch_room_reports(uuid) to authenticated;
grant execute on function public.aseel_watch_room_review_report(uuid, text) to authenticated;
grant execute on function public.aseel_watch_room_add_moment(uuid, bigint, text) to authenticated;
grant execute on function public.aseel_watch_room_moments(uuid) to authenticated;
grant execute on function public.aseel_watch_room_delete_moment(uuid) to authenticated;
grant execute on function public.aseel_watch_room_set_content(uuid, text, text, text) to authenticated;
grant execute on function public.aseel_update_watch_room_state(uuid, bigint, boolean, numeric, text) to authenticated;
grant execute on function public.aseel_update_watch_room_state(uuid, bigint, boolean, numeric) to authenticated;
grant execute on function public.aseel_join_watch_room(text) to authenticated;
