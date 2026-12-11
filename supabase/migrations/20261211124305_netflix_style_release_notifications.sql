-- Netflix-style release notifications for newly published catalogue content.
-- Notifications are generated only when content becomes visible to viewers.
create or replace function public.aseel_notify_new_catalog_release()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_status text := coalesce(new.status, '');
  v_rights text := coalesce(new.rights_status, 'approved');
  v_old_status text := '';
  v_old_rights text := '';
  v_item_type text;
  v_title text;
  v_body text;
begin
  if tg_op = 'UPDATE' then
    v_old_status := coalesce(old.status, '');
    v_old_rights := coalesce(old.rights_status, 'approved');
    if v_old_status = 'published' and v_old_rights = 'approved' then
      return new;
    end if;
  end if;

  if v_status <> 'published' or v_rights <> 'approved' then
    return new;
  end if;

  v_item_type := case tg_table_name
    when 'aseel_movies' then 'movie'
    when 'aseel_series' then 'series'
    when 'aseel_channels' then 'channel'
    when 'aseel_episodes' then 'episode'
    else null
  end;
  if v_item_type is null then return new; end if;

  v_title := coalesce(nullif(to_jsonb(new)->>'title_ar',''),
                      nullif(to_jsonb(new)->>'title',''),
                      case when v_item_type = 'movie' then 'فيلم جديد'
                           when v_item_type = 'series' then 'مسلسل جديد'
                           when v_item_type = 'channel' then 'قناة جديدة'
                           else 'حلقة جديدة' end);
  v_body := case v_item_type
    when 'movie' then 'أضيف فيلم جديد إلى مكتبة العز TV. اكتشفه الآن.'
    when 'series' then 'أضيف مسلسل جديد إلى مكتبة العز TV. ابدأ المشاهدة.'
    when 'channel' then 'انضمت قناة جديدة إلى البث المباشر في العز TV.'
    else 'أضيفت حلقة جديدة إلى مكتبة العز TV.'
  end;

  insert into public.aseel_notifications
    (user_id, title, body, notification_type, item_type, item_id)
  select u.id, v_title, v_body, 'new_content', v_item_type, (to_jsonb(new)->>'id')::uuid
  from auth.users u
  left join public.aseel_viewer_profiles p on p.user_id = u.id
  where coalesce(p.notifications_enabled, true) = true;

  return new;
end;
$$;

revoke all on function public.aseel_notify_new_catalog_release() from public, anon, authenticated;

drop trigger if exists aseel_new_movie_notification on public.aseel_movies;
create trigger aseel_new_movie_notification
after insert or update of status, rights_status on public.aseel_movies
for each row execute function public.aseel_notify_new_catalog_release();

drop trigger if exists aseel_new_series_notification on public.aseel_series;
create trigger aseel_new_series_notification
after insert or update of status, rights_status on public.aseel_series
for each row execute function public.aseel_notify_new_catalog_release();

drop trigger if exists aseel_new_channel_notification on public.aseel_channels;
create trigger aseel_new_channel_notification
after insert or update of status, rights_status on public.aseel_channels
for each row execute function public.aseel_notify_new_catalog_release();

drop trigger if exists aseel_new_episode_notification on public.aseel_episodes;
create trigger aseel_new_episode_notification
after insert or update of status, rights_status on public.aseel_episodes
for each row execute function public.aseel_notify_new_catalog_release();

create index if not exists aseel_notifications_feed_idx
on public.aseel_notifications(user_id, created_at desc);
