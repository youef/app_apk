-- Expanded notification platform: preferences, deduplication, rich cards and push delivery queue.
-- Safe to apply more than once. Existing notifications are retained.

alter table public.aseel_notifications
  add column if not exists poster_url text,
  add column if not exists backdrop_url text,
  add column if not exists release_year integer,
  add column if not exists deep_link text,
  add column if not exists metadata jsonb not null default '{}'::jsonb,
  add column if not exists dedupe_key text;

create unique index if not exists aseel_notifications_user_dedupe_uidx
  on public.aseel_notifications(user_id, dedupe_key)
  where dedupe_key is not null;

create table if not exists public.aseel_notification_preferences (
  user_id uuid primary key references auth.users(id) on delete cascade,
  enabled boolean not null default true,
  enabled_types text[] not null default array['movie','series','channel','episode']::text[],
  category_ids uuid[] not null default '{}'::uuid[],
  personalized_only boolean not null default false,
  delivery_mode text not null default 'immediate'
    check (delivery_mode in ('immediate','daily','weekly','off')),
  push_enabled boolean not null default true,
  quiet_hours_start time,
  quiet_hours_end time,
  timezone text not null default 'Asia/Riyadh',
  updated_at timestamptz not null default now(),
  constraint aseel_notification_preferences_types_check
    check (enabled_types <@ array['movie','series','channel','episode']::text[])
);

alter table public.aseel_notification_preferences enable row level security;
drop policy if exists aseel_notification_preferences_owner_select on public.aseel_notification_preferences;
create policy aseel_notification_preferences_owner_select
  on public.aseel_notification_preferences for select to authenticated
  using (user_id = auth.uid());
drop policy if exists aseel_notification_preferences_owner_insert on public.aseel_notification_preferences;
create policy aseel_notification_preferences_owner_insert
  on public.aseel_notification_preferences for insert to authenticated
  with check (user_id = auth.uid());
drop policy if exists aseel_notification_preferences_owner_update on public.aseel_notification_preferences;
create policy aseel_notification_preferences_owner_update
  on public.aseel_notification_preferences for update to authenticated
  using (user_id = auth.uid()) with check (user_id = auth.uid());

create table if not exists public.aseel_push_devices (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  device_id text not null,
  platform text not null check (platform in ('ios','android')),
  provider text not null check (provider in ('apns','fcm')),
  push_token text not null,
  app_version text,
  active boolean not null default true,
  last_seen_at timestamptz not null default now(),
  created_at timestamptz not null default now(),
  unique(user_id, device_id, provider)
);
create index if not exists aseel_push_devices_user_active_idx
  on public.aseel_push_devices(user_id, active);

alter table public.aseel_push_devices enable row level security;
drop policy if exists aseel_push_devices_owner_select on public.aseel_push_devices;
create policy aseel_push_devices_owner_select on public.aseel_push_devices
  for select to authenticated using (user_id = auth.uid());
drop policy if exists aseel_push_devices_owner_insert on public.aseel_push_devices;
create policy aseel_push_devices_owner_insert on public.aseel_push_devices
  for insert to authenticated with check (user_id = auth.uid());
drop policy if exists aseel_push_devices_owner_update on public.aseel_push_devices;
create policy aseel_push_devices_owner_update on public.aseel_push_devices
  for update to authenticated using (user_id = auth.uid()) with check (user_id = auth.uid());
drop policy if exists aseel_push_devices_owner_delete on public.aseel_push_devices;
create policy aseel_push_devices_owner_delete on public.aseel_push_devices
  for delete to authenticated using (user_id = auth.uid());

create table if not exists public.aseel_notification_outbox (
  id uuid primary key default gen_random_uuid(),
  notification_id uuid not null references public.aseel_notifications(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  status text not null default 'pending'
    check (status in ('pending','processing','sent','failed','cancelled')),
  attempts integer not null default 0,
  available_at timestamptz not null default now(),
  locked_at timestamptz,
  sent_at timestamptz,
  last_error text,
  created_at timestamptz not null default now(),
  unique(notification_id)
);
create index if not exists aseel_notification_outbox_pending_idx
  on public.aseel_notification_outbox(status, available_at)
  where status in ('pending','failed');

alter table public.aseel_notification_outbox enable row level security;
revoke all on public.aseel_notification_outbox from anon, authenticated;
grant all on public.aseel_notification_outbox to service_role;


-- Explicit Data API grants; RLS remains the row-level security boundary.
grant select, update on public.aseel_notifications to authenticated;
grant select, insert, update, delete on public.aseel_notification_preferences to authenticated;
grant select, insert, update, delete on public.aseel_push_devices to authenticated;

-- Replace the initial fan-out trigger with preference-aware, deduplicated delivery.
create or replace function public.aseel_notify_new_catalog_release()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_row jsonb := to_jsonb(new);
  v_old jsonb;
  v_status text;
  v_rights text;
  v_item_type text;
  v_item_id uuid;
  v_title text;
  v_description text;
  v_poster text;
  v_backdrop text;
  v_year integer;
  v_category uuid;
  v_series_title text;
  v_body text;
  v_link text;
  v_meta jsonb;
begin
  v_status := coalesce(v_row->>'status','');
  v_rights := coalesce(v_row->>'rights_status','');
  if tg_op = 'UPDATE' then
    v_old := to_jsonb(old);
    if coalesce(v_old->>'status','') = 'published'
       and coalesce(v_old->>'rights_status','') = 'approved' then
      return new;
    end if;
  end if;
  if v_status <> 'published' or v_rights <> 'approved' then return new; end if;

  v_item_type := case tg_table_name
    when 'aseel_movies' then 'movie'
    when 'aseel_series' then 'series'
    when 'aseel_channels' then 'channel'
    when 'aseel_episodes' then 'episode'
    else null end;
  if v_item_type is null then return new; end if;

  v_item_id := (v_row->>'id')::uuid;
  v_title := coalesce(nullif(v_row->>'title_ar',''), nullif(v_row->>'title',''),
    case v_item_type when 'movie' then 'فيلم جديد'
      when 'series' then 'مسلسل جديد' when 'channel' then 'قناة جديدة'
      else 'حلقة جديدة' end);
  v_description := nullif(v_row->>'description','');
  v_poster := nullif(v_row->>'poster_url','');
  v_backdrop := nullif(v_row->>'backdrop_url','');
  v_year := nullif(v_row->>'release_year','')::integer;
  v_category := nullif(v_row->>'category_id','')::uuid;
  if v_item_type = 'episode' then
    -- Episodes inherit personalization category and artwork from their parent series.
    select coalesce(v_category,s.category_id), coalesce(v_poster,s.poster_url),
      coalesce(v_backdrop,s.backdrop_url), coalesce(v_year,s.release_year), s.title_ar
    into v_category,v_poster,v_backdrop,v_year,v_series_title
    from public.aseel_seasons sea
    join public.aseel_series s on s.id=sea.series_id
    where sea.id=(v_row->>'season_id')::uuid
      and s.status='published' and s.rights_status='approved';
    if v_series_title is null then return new; end if;
    v_body := case when v_series_title is not null
      then 'حلقة جديدة من مسلسل ' || v_series_title || ' متاحة الآن.'
      else 'حلقة جديدة متاحة الآن. تابع مشاهدة المسلسل في العز TV.' end;
  else
    v_body := coalesce(v_description, case v_item_type
      when 'movie' then 'أضيف فيلم جديد إلى مكتبة العز TV.'
      when 'series' then 'أضيف مسلسل جديد إلى مكتبة العز TV.'
      when 'channel' then 'قناة جديدة متاحة ضمن البث المباشر.'
      else 'أضيف محتوى جديد إلى مكتبة العز TV.' end);
  end if;
  v_link := 'alezz://content/' || v_item_type || '/' || v_item_id::text;
  v_meta := jsonb_strip_nulls(jsonb_build_object(
    'item_type',v_item_type,'item_id',v_item_id,'category_id',v_category,
    'poster_url',v_poster,'backdrop_url',v_backdrop,'release_year',v_year,
    'description',v_description,'series_title',v_series_title,'published_at',now()
  ));

  with eligible as (
    select u.id as user_id
    from auth.users u
    left join public.aseel_viewer_profiles vp on vp.user_id = u.id
    left join public.aseel_notification_preferences pref on pref.user_id = u.id
    where coalesce(vp.notifications_enabled,true)
      and coalesce(pref.enabled,true)
      and coalesce(pref.delivery_mode,'immediate') <> 'off'
      and v_item_type = any(coalesce(pref.enabled_types,array['movie','series','channel','episode']::text[]))
      and (
        not coalesce(pref.personalized_only,false)
        or (
          cardinality(coalesce(pref.category_ids,'{}'::uuid[])) > 0
          and v_category is not null
          and v_category = any(pref.category_ids)
        )
      )
  ), inserted as (
    insert into public.aseel_notifications
      (user_id,title,body,notification_type,item_type,item_id,poster_url,backdrop_url,release_year,deep_link,metadata,dedupe_key)
    select e.user_id,v_title,v_body,'new_content',v_item_type,v_item_id,
      v_poster,v_backdrop,v_year,v_link,v_meta,
      v_item_type || ':' || v_item_id::text
    from eligible e
    on conflict (user_id,dedupe_key) where dedupe_key is not null do nothing
    returning id,user_id
  )
  insert into public.aseel_notification_outbox(notification_id,user_id)
  select id,user_id from inserted
  on conflict (notification_id) do nothing;

  return new;
end;
$$;

revoke all on function public.aseel_notify_new_catalog_release() from public, anon, authenticated;
