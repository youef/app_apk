-- Reduce callable surface of SECURITY DEFINER routines.
-- Some admin/progress routines are supplied by optional historical migrations
-- that are not yet fully reconstructed in this branch. Guard their grants so a
-- clean install does not fail when those optional routines are absent.
do $grant_existing$
begin
  if to_regprocedure('public.aseel_is_admin_user()') is not null then
    execute 'revoke all on function public.aseel_is_admin_user() from public, anon';
    execute 'grant execute on function public.aseel_is_admin_user() to authenticated';
  end if;

  if to_regprocedure('public.aseel_record_watch_progress(text,uuid,uuid,uuid,bigint,bigint,boolean)') is not null then
    execute 'revoke all on function public.aseel_record_watch_progress(text,uuid,uuid,uuid,bigint,bigint,boolean) from public, anon';
    execute 'grant execute on function public.aseel_record_watch_progress(text,uuid,uuid,uuid,bigint,bigint,boolean) to authenticated';
  end if;
end;
$grant_existing$;

-- These two trigger functions are created by the local profile foundation migration.
revoke all on function public.aseel_limit_profiles() from public, anon, authenticated;
revoke all on function public.aseel_validate_profile_owner() from public, anon, authenticated;
