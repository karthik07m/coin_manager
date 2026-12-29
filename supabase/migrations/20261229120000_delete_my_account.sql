-- Stop unless this is Coinly's own database: deleting an auth user must not
-- take another app's data with it.
do $$
begin
  if to_regclass('public.sync_rows') is null or to_regclass('public.ai_usage') is null then
    raise exception 'Not the Coinly database. Nothing was changed.';
  end if;
  if exists (
    select 1 from pg_constraint
    where contype = 'f' and confrelid = 'auth.users'::regclass
      and connamespace <> 'auth'::regnamespace
      and conrelid not in ('public.sync_rows'::regclass, 'public.ai_usage'::regclass)
  ) then
    raise exception 'Another app shares these accounts. Nothing was changed.';
  end if;
end $$;

-- Lets a Cloud Sync user delete their own account from the app or web app
-- (Google Play requires both). Their sync_rows go with it, through the
-- on delete cascade. The AI assistant's anonymous users are left alone.
create or replace function public.delete_my_account()
returns void
language sql
security definer
set search_path = ''
as $$
  delete from auth.users
  where id = (select auth.uid()) and not coalesce(is_anonymous, false);
$$;

revoke all on function public.delete_my_account() from public, anon;
grant execute on function public.delete_my_account() to authenticated;
