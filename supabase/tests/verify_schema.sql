-- Read-only structural verification. Safe to run against a real project:
--   psql "$SUPABASE_DB_URL" -v ON_ERROR_STOP=1 -f supabase/tests/verify_schema.sql
-- (or paste into the Supabase SQL editor). Raises an error on the first failure.

do $$
declare
  expected_tables text[] := array[
    'profiles', 'filter_categories', 'filters', 'subscription_plans',
    'user_subscriptions', 'referrals', 'notifications',
    'notification_deliveries', 'user_devices', 'usage_events',
    'app_settings', 'app_languages', 'feedback', 'admin_preferences'
  ];
  t text;
begin
  foreach t in array expected_tables loop
    if to_regclass('public.' || t) is null then
      raise exception 'Missing table public.%', t;
    end if;

    if not (select relrowsecurity from pg_class where oid = ('public.' || t)::regclass) then
      raise exception 'RLS is NOT enabled on public.%', t;
    end if;

    if not exists (select 1 from pg_policies where schemaname = 'public' and tablename = t) then
      raise exception 'No RLS policies on public.%', t;
    end if;

    if has_table_privilege('anon', 'public.' || t, 'select,insert,update,delete') then
      raise exception 'anon has table privileges on public.%', t;
    end if;
  end loop;
  raise notice 'ok - % tables exist, RLS enabled, policies present, anon has no access', array_length(expected_tables, 1);

  -- Every public table must have RLS enabled (catches tables added later).
  if exists (
    select 1 from pg_tables where schemaname = 'public' and not rowsecurity
  ) then
    raise exception 'A table in schema public has RLS disabled';
  end if;
  raise notice 'ok - no public table without RLS';

  if (select count(*) from storage.buckets
      where id in ('filter-assets', 'filter-previews') and public = false) <> 2 then
    raise exception 'Storage buckets filter-assets / filter-previews missing or public';
  end if;
  raise notice 'ok - storage buckets exist and are private';

  if not exists (
    select 1 from pg_trigger
    where tgrelid = 'auth.users'::regclass and tgname = 'on_auth_user_created' and not tgisinternal
  ) then
    raise exception 'Signup trigger on_auth_user_created is missing';
  end if;
  raise notice 'ok - signup trigger present';

  if has_function_privilege('anon', 'public.is_admin()', 'execute') then
    raise exception 'anon can execute public.is_admin()';
  end if;
  if has_function_privilege('authenticated', 'public.handle_new_user()', 'execute') then
    raise exception 'authenticated can execute public.handle_new_user()';
  end if;
  raise notice 'ok - internal functions are not exposed to client roles';
end $$;
