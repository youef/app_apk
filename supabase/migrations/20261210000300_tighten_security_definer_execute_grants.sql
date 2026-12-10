-- Reduce callable surface of SECURITY DEFINER routines.
-- Trigger functions are invoked by their triggers; clients do not need EXECUTE.
revoke all on function public.aseel_is_admin_user() from public, anon;
grant execute on function public.aseel_is_admin_user() to authenticated;

revoke all on function public.aseel_record_watch_progress(
  text, uuid, uuid, uuid, bigint, bigint, boolean
) from public, anon;
grant execute on function public.aseel_record_watch_progress(
  text, uuid, uuid, uuid, bigint, bigint, boolean
) to authenticated;

revoke all on function public.aseel_limit_profiles() from public, anon, authenticated;
revoke all on function public.aseel_validate_profile_owner() from public, anon, authenticated;
