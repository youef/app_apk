-- Keep the fresh-install profile limit identical to production: four profiles per account.
create or replace function public.aseel_limit_profiles()
returns trigger
language plpgsql
security definer
set search_path = public
as $profile_limit$
begin
  perform pg_advisory_xact_lock(hashtextextended(new.owner_user_id::text, 0));
  if (
    select count(*)
    from public.aseel_profiles p
    where p.owner_user_id = new.owner_user_id
  ) >= 4 then
    raise exception 'maximum of four viewer profiles per account';
  end if;
  return new;
end;
$profile_limit$;

revoke all on function public.aseel_limit_profiles() from public, anon, authenticated;
