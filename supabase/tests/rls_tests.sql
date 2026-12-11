-- RLS / constraint / trigger tests. Run by supabase/tests/run_local.sh against
-- a throwaway local PostgreSQL (with support/00_supabase_shim.sql applied).
-- Everything happens inside one transaction that is rolled back at the end.
-- Fixture rows exist only inside that transaction; nothing is persisted.

\set ON_ERROR_STOP on
\set QUIET on
set client_min_messages = notice;

begin;

-- ---------------------------------------------------------------------------
-- Test helpers (schema "test" is created and dropped inside the transaction)
-- ---------------------------------------------------------------------------
create schema test;
grant usage on schema test to public;

create function test.assert(cond boolean, msg text) returns void
language plpgsql as $$
begin
  if cond is not true then
    raise exception 'FAIL: %', msg;
  end if;
  raise notice 'ok   - %', msg;
end $$;

-- Run a statement as the current role; true when it raised (optionally a given SQLSTATE).
create function test.throws(stmt text, expected_state text default null) returns boolean
language plpgsql as $$
begin
  execute stmt;
  return false;
exception when others then
  if expected_state is null or sqlstate = expected_state then
    return true;
  end if;
  raise exception 'unexpected SQLSTATE % (%) for: %', sqlstate, sqlerrm, stmt;
end $$;

create function test.count(q text) returns bigint
language plpgsql as $$
declare n bigint;
begin
  execute 'select count(*) from (' || q || ') s' into n;
  return n;
end $$;

create function test.affected(stmt text) returns bigint
language plpgsql as $$
declare n bigint;
begin
  execute stmt;
  get diagnostics n = row_count;
  return n;
end $$;

-- Switch identity: role 'postgres' (superuser), 'anon', 'service_role', or
-- 'authenticated' with the given user id as the JWT subject.
create function test.become(who text, uid uuid default null) returns void
language plpgsql as $$
begin
  execute 'reset role';
  perform set_config('request.jwt.claims',
    case when uid is null then '' else json_build_object('sub', uid, 'role', who)::text end,
    true);
  if who <> 'postgres' then
    execute format('set local role %I', who);
  end if;
end $$;

-- Fixed ids
\set a      '''a0000000-0000-0000-0000-000000000001'''
\set b      '''a0000000-0000-0000-0000-000000000002'''
\set c      '''a0000000-0000-0000-0000-000000000003'''
\set adm    '''a0000000-0000-0000-0000-0000000000ad'''
\set iadm   '''a0000000-0000-0000-0000-0000000000ae'''
\set cat1   '''c0000000-0000-0000-0000-000000000001'''
\set cat2   '''c0000000-0000-0000-0000-000000000002'''
\set fact   '''f0000000-0000-0000-0000-000000000001'''
\set finact '''f0000000-0000-0000-0000-000000000002'''
\set fincat '''f0000000-0000-0000-0000-000000000003'''

-- ---------------------------------------------------------------------------
-- Fixtures (as superuser, i.e. the migration owner)
-- ---------------------------------------------------------------------------
select test.become('postgres');

insert into auth.users (id, email) values
  (:a,    'a@example.test'),
  (:b,    'b@example.test'),
  (:c,    'c@example.test'),
  (:adm,  'admin@example.test'),
  (:iadm, 'inactive-admin@example.test');

update public.profiles set role = 'admin' where id in (:adm, :iadm);
update public.profiles set is_active = false where id = :iadm;

insert into public.filter_categories (id, name, is_active) values
  (:cat1, 'Active category', true),
  (:cat2, 'Inactive category', false);

insert into public.filters (id, category_id, name, asset_path, thumbnail_path, is_active) values
  (:fact,   :cat1, 'Active filter',          :fact   || '/lens.bin', :fact   || '/thumb.png', true),
  (:finact, :cat1, 'Inactive filter',        :finact || '/lens.bin', :finact || '/thumb.png', false),
  (:fincat, :cat2, 'Active in inactive cat', :fincat || '/lens.bin', :fincat || '/thumb.png', true);

insert into public.subscription_plans (id, name, price_amount, currency_code, duration_days, is_active) values
  ('b0000000-0000-0000-0000-000000000001', 'Active plan',   99.00, 'INR', 30, true),
  ('b0000000-0000-0000-0000-000000000002', 'Inactive plan', 49.00, 'INR', 30, false);

insert into public.user_subscriptions (id, user_id, plan_id, starts_at, expires_at, platform, store_transaction_id) values
  ('d0000000-0000-0000-0000-000000000001', :a, 'b0000000-0000-0000-0000-000000000001',
   now(), now() + interval '30 days', 'android', 'txn-1');

insert into public.referrals (referrer_id, referred_id, referral_code_used)
select :a, :b, referral_code from public.profiles where id = :a;

insert into public.notifications (id, title, body, created_by) values
  ('e0000000-0000-0000-0000-000000000001', 'N1', 'for A', :adm),
  ('e0000000-0000-0000-0000-000000000002', 'N2', 'for B', :adm);
insert into public.notification_deliveries (notification_id, user_id) values
  ('e0000000-0000-0000-0000-000000000001', :a),
  ('e0000000-0000-0000-0000-000000000002', :b);

insert into public.user_devices (id, user_id, platform, push_token) values
  ('9a000000-0000-0000-0000-000000000001', :a, 'android', 'token-a'),
  ('9a000000-0000-0000-0000-000000000002', :b, 'ios',     'token-b');

insert into public.usage_events (user_id, event_type, filter_id, platform)
values (:b, 'filter_applied', :fact, 'android');

insert into storage.objects (bucket_id, name) values
  ('filter-assets',   :fact   || '/lens.bin'),
  ('filter-assets',   :finact || '/lens.bin'),
  ('filter-assets',   :fincat || '/lens.bin'),
  ('filter-previews', :fact   || '/thumb.png'),
  ('filter-previews', :finact || '/thumb.png');

-- ===========================================================================
-- 1. Signup trigger / profile creation
-- ===========================================================================
\echo '== signup & profiles =='
select test.assert((select count(*) from public.profiles) = 5, 'profile auto-created for every auth user');
select test.assert((select role from public.profiles where id = :a) = 'customer', 'new user is a customer');
select test.assert((select referral_code ~ '^[A-Z0-9]{8}$' from public.profiles where id = :a), 'referral code generated');

insert into auth.users (id, email, raw_user_meta_data, raw_app_meta_data) values
  ('a0000000-0000-0000-0000-0000000000f1', 'evil@example.test',
   '{"role":"admin","is_active":true,"language_code":"hi","full_name":"  Eve  "}',
   '{"role":"admin"}'),
  ('a0000000-0000-0000-0000-0000000000f2', 'badlang@example.test',
   '{"language_code":"NOT_A_LANG"}', '{}');
select test.assert((select role from public.profiles where id = 'a0000000-0000-0000-0000-0000000000f1') = 'customer',
  'role in signup metadata is ignored (no self-promotion at signup)');
select test.assert((select language_code from public.profiles where id = 'a0000000-0000-0000-0000-0000000000f1') = 'hi',
  'valid language preference is stored');
select test.assert((select full_name from public.profiles where id = 'a0000000-0000-0000-0000-0000000000f1') = 'Eve',
  'full name is trimmed');
select test.assert((select language_code from public.profiles where id = 'a0000000-0000-0000-0000-0000000000f2') = 'en',
  'invalid language falls back to en');
select test.assert((select count(distinct referral_code) from public.profiles) = (select count(*) from public.profiles),
  'referral codes are unique');

update auth.users set email = 'a-new@example.test' where id = :a;
select test.assert((select email from public.profiles where id = :a) = 'a-new@example.test', 'email change syncs to profile');
update auth.users set email = 'a@example.test' where id = :a;

-- updated_at trigger (now() is frozen inside a transaction, so age the row first)
update public.filter_categories set updated_at = now() - interval '1 day' where id = :cat1;
update public.filter_categories set description = 'x' where id = :cat1;
select test.assert((select updated_at > now() - interval '1 hour' from public.filter_categories where id = :cat1),
  'updated_at trigger refreshes the timestamp');

-- ===========================================================================
-- 2. profiles RLS and role-escalation protection
-- ===========================================================================
\echo '== profiles RLS =='
select test.become('authenticated', :a);
select test.assert(test.count('select 1 from public.profiles') = 1, 'customer sees only their own profile');
select test.assert(test.affected($$update public.profiles set full_name = 'Alice' where id = 'a0000000-0000-0000-0000-000000000001'$$) = 1,
  'customer can edit own full_name');
select test.assert(test.affected($$update public.profiles set language_code = 'hi' where id = 'a0000000-0000-0000-0000-000000000001'$$) = 1,
  'customer can edit own language');
select test.assert(test.affected($$update public.profiles set full_name = 'Hacked' where id = 'a0000000-0000-0000-0000-000000000002'$$) = 0,
  'customer cannot edit another user''s profile');
select test.assert(test.throws($$update public.profiles set role = 'admin' where id = 'a0000000-0000-0000-0000-000000000001'$$, '42501'),
  'customer cannot change their own role');
select test.assert(test.throws($$update public.profiles set is_active = true where id = 'a0000000-0000-0000-0000-000000000001'$$, '42501'),
  'customer cannot change is_active');
select test.assert(test.throws($$update public.profiles set referral_code = 'AAAAAAAA' where id = 'a0000000-0000-0000-0000-000000000001'$$, '42501'),
  'customer cannot change referral_code');
select test.assert(test.throws($$update public.profiles set email = 'x@x.test' where id = 'a0000000-0000-0000-0000-000000000001'$$, '42501'),
  'customer cannot change email column directly');
select test.assert(test.throws($$update public.profiles set language_code = 'not a code' where id = 'a0000000-0000-0000-0000-000000000001'$$, '23514'),
  'invalid language code rejected by constraint');
select test.assert(test.throws($$delete from public.profiles where id = 'a0000000-0000-0000-0000-000000000001'$$, '42501'),
  'customer cannot delete profile rows');
select test.assert(test.throws($$insert into public.profiles (id) values (gen_random_uuid())$$, '42501'),
  'customer cannot insert profile rows');
select test.assert(not public.is_admin(), 'is_admin() is false for a customer');

select test.become('postgres');
select test.assert((select role from public.profiles where id = :a) = 'customer', 'role unchanged after attempts');

-- Defence in depth: even if column grants were widened, the trigger blocks it.
grant update (role) on public.profiles to authenticated;
select test.become('authenticated', :a);
select test.assert(test.throws($$update public.profiles set role = 'admin' where id = 'a0000000-0000-0000-0000-000000000001'$$, '42501'),
  'guard trigger blocks role change even with a widened grant');
select test.become('postgres');
revoke update (role) on public.profiles from authenticated;

select test.become('authenticated', :adm);
select test.assert(test.count('select 1 from public.profiles') >= 5, 'admin can read all profiles');
select test.assert(public.is_admin(), 'is_admin() is true for an active admin');
select test.assert(test.throws($$update public.profiles set role = 'admin' where id = 'a0000000-0000-0000-0000-000000000001'$$, '42501'),
  'admin session cannot change roles either (backend/service role only)');
select test.assert(test.throws($$update public.profiles set role = 'customer' where id = 'a0000000-0000-0000-0000-0000000000ad'$$, '42501'),
  'admin cannot demote themselves via client session');

select test.become('authenticated', :iadm);
select test.assert(not public.is_admin(), 'deactivated admin is not an admin');
select test.assert(test.count('select 1 from public.profiles') = 1, 'deactivated admin sees only their own profile');

select test.become('service_role');
select test.assert(test.affected($$update public.profiles set role = 'admin' where id = 'a0000000-0000-0000-0000-000000000003'$$) = 1,
  'service role (backend) can change roles');
select test.assert(test.affected($$update public.profiles set role = 'customer' where id = 'a0000000-0000-0000-0000-000000000003'$$) = 1,
  'service role can revert roles');

-- ===========================================================================
-- 3. anon has no access
-- ===========================================================================
\echo '== anon =='
select test.become('anon');
select test.assert(test.throws('select 1 from public.' || t || ' limit 1', '42501'), 'anon cannot read public.' || t)
from unnest(array['profiles','filter_categories','filters','subscription_plans','user_subscriptions',
                  'referrals','notifications','notification_deliveries','user_devices','usage_events']) t;
select test.assert(test.count('select 1 from storage.objects') = 0, 'anon sees no storage objects');
select test.assert(test.throws('select public.is_admin()', '42501'), 'anon cannot call is_admin()');

-- ===========================================================================
-- 4. Filters and categories
-- ===========================================================================
\echo '== filters & categories =='
select test.become('authenticated', :a);
select test.assert(test.count('select 1 from public.filters') = 1, 'customer sees only the active filter in an active category');
select test.assert((select name from public.filters) = 'Active filter', 'visible filter is the right one');
select test.assert(test.count('select 1 from public.filter_categories') = 1, 'customer sees only active categories');
select test.assert(test.throws($$insert into public.filter_categories (name) values ('Mine')$$, '42501'), 'customer cannot add a category');
select test.assert(test.throws($$insert into public.filters (category_id, name) values ('c0000000-0000-0000-0000-000000000001', 'Mine')$$, '42501'),
  'customer cannot add a filter');
select test.assert(test.affected($$update public.filters set is_active = false where id = 'f0000000-0000-0000-0000-000000000001'$$) = 0,
  'customer cannot disable a filter');
select test.assert(test.affected($$delete from public.filters where id = 'f0000000-0000-0000-0000-000000000001'$$) = 0,
  'customer cannot delete a filter');
select test.assert(test.affected($$update public.filter_categories set name = 'x' where id = 'c0000000-0000-0000-0000-000000000001'$$) = 0,
  'customer cannot edit a category');

select test.become('authenticated', :adm);
select test.assert(test.count('select 1 from public.filters') = 3, 'admin sees all filters');
select test.assert(test.count('select 1 from public.filter_categories') = 2, 'admin sees all categories');
select test.assert(test.affected($$insert into public.filter_categories (name) values ('New category')$$) = 1, 'admin can add a category');
select test.assert(test.affected($$update public.filters set is_active = false where id = 'f0000000-0000-0000-0000-000000000001'$$) = 1, 'admin can disable a filter');
select test.assert(test.affected($$update public.filters set is_active = true where id = 'f0000000-0000-0000-0000-000000000001'$$) = 1, 'admin can re-enable a filter');
select test.assert(test.affected($$insert into public.filters (category_id, name) values ('c0000000-0000-0000-0000-000000000001', 'Draft')$$) = 1,
  'admin can create an inactive draft filter without assets');
select test.assert(test.throws($$insert into public.filters (category_id, name, is_active) values ('c0000000-0000-0000-0000-000000000001', 'No assets', true)$$, '23514'),
  'a filter cannot be activated without asset + thumbnail');
select test.assert(test.throws($$insert into public.filters (id, category_id, name, asset_path) values ('f0000000-0000-0000-0000-0000000000aa', 'c0000000-0000-0000-0000-000000000001', 'Bad path', 'other-id/lens.bin')$$, '23514'),
  'asset path must start with the filter id');
select test.assert(test.throws($$delete from public.filter_categories where id = 'c0000000-0000-0000-0000-000000000001'$$, '23503'),
  'a category with filters cannot be deleted');
select test.assert(test.throws($$insert into public.filter_categories (name) values ('active CATEGORY')$$, '23505'),
  'category names are unique (case-insensitive)');
select test.assert(test.affected($$delete from public.filters where name = 'Draft'$$) = 1, 'admin can delete a filter');

-- ===========================================================================
-- 5. Subscription plans and user subscriptions
-- ===========================================================================
\echo '== subscriptions =='
select test.become('authenticated', :a);
select test.assert(test.count('select 1 from public.subscription_plans') = 1, 'customer sees only active plans');
select test.assert(test.throws($$insert into public.subscription_plans (name, price_amount, currency_code, duration_days) values ('Free', 0, 'INR', 30)$$, '42501'),
  'customer cannot create plans');
select test.assert(test.count('select 1 from public.user_subscriptions') = 1, 'customer sees their own subscription');
select test.assert(test.throws($$insert into public.user_subscriptions (user_id, plan_id, starts_at, expires_at)
  values ('a0000000-0000-0000-0000-000000000001', 'b0000000-0000-0000-0000-000000000001', now(), now() + interval '1 year')$$, '42501'),
  'customer cannot grant themselves a subscription');
select test.assert(test.affected($$update public.user_subscriptions set expires_at = now() + interval '10 years'$$) = 0,
  'customer cannot extend their own subscription');
select test.assert(test.affected($$delete from public.user_subscriptions$$) = 0, 'customer cannot delete subscriptions');

select test.become('authenticated', :b);
select test.assert(test.count('select 1 from public.user_subscriptions') = 0, 'customer cannot see another user''s subscription');

select test.become('authenticated', :adm);
select test.assert(test.count('select 1 from public.subscription_plans') = 2, 'admin sees all plans');
select test.assert(test.affected($$update public.subscription_plans set is_active = false where name = 'Active plan'$$) = 1, 'admin can deactivate a plan');
select test.assert(test.throws($$insert into public.subscription_plans (name, price_amount, currency_code, duration_days) values ('Bad', -1, 'INR', 30)$$, '23514'),
  'negative price rejected');
select test.assert(test.throws($$insert into public.subscription_plans (name, price_amount, currency_code, duration_days) values ('Bad2', 1, 'inr', 30)$$, '23514'),
  'currency code must be 3 uppercase letters');
select test.assert(test.count('select 1 from public.user_subscriptions') = 1, 'admin sees all subscriptions');
select test.assert(test.affected($$update public.user_subscriptions set status = 'cancelled', cancelled_at = now()$$) = 1, 'admin can update subscription status');
select test.assert(test.affected($$insert into public.user_subscriptions (user_id, plan_id, starts_at, expires_at)
  values ('a0000000-0000-0000-0000-000000000002', 'b0000000-0000-0000-0000-000000000001', now(), now() + interval '30 days')$$) = 1,
  'admin can grant a manual subscription (no store reference)');
select test.assert(test.throws($$insert into public.user_subscriptions (user_id, plan_id, starts_at, expires_at)
  values ('a0000000-0000-0000-0000-000000000002', 'b0000000-0000-0000-0000-000000000001', now(), now())$$, '23514'),
  'expires_at must be after starts_at');
select test.assert(test.throws($$insert into public.user_subscriptions (user_id, plan_id, starts_at, expires_at, platform)
  values ('a0000000-0000-0000-0000-000000000002', 'b0000000-0000-0000-0000-000000000001', now(), now() + interval '1 day', 'ios')$$, '23514'),
  'platform and store_transaction_id must be set together');
select test.assert(test.throws($$insert into public.user_subscriptions (user_id, plan_id, starts_at, expires_at, platform, store_transaction_id)
  values ('a0000000-0000-0000-0000-000000000002', 'b0000000-0000-0000-0000-000000000001', now(), now() + interval '1 day', 'android', 'txn-1')$$, '23505'),
  'a store transaction can only be recorded once');

-- ===========================================================================
-- 6. Referrals
-- ===========================================================================
\echo '== referrals =='
select test.become('authenticated', :a);
select test.assert(test.count('select 1 from public.referrals') = 1, 'referrer sees the referral');
select test.become('authenticated', :b);
select test.assert(test.count('select 1 from public.referrals') = 1, 'referred user sees the referral');
select test.assert(test.throws($$insert into public.referrals (referrer_id, referred_id, referral_code_used)
  values ('a0000000-0000-0000-0000-000000000002', 'a0000000-0000-0000-0000-000000000003', 'AAAAAAAA')$$, '42501'),
  'customer cannot insert referrals');
select test.become('authenticated', :c);
select test.assert(test.count('select 1 from public.referrals') = 0, 'unrelated user sees no referrals');
select test.become('authenticated', :adm);
select test.assert(test.count('select 1 from public.referrals') = 1, 'admin sees all referrals');
select test.assert(test.throws($$insert into public.referrals (referrer_id, referred_id, referral_code_used)
  values ('a0000000-0000-0000-0000-000000000003', 'a0000000-0000-0000-0000-000000000003', 'AAAAAAAA')$$, '23514'),
  'self-referral rejected');
select test.assert(test.throws($$insert into public.referrals (referrer_id, referred_id, referral_code_used)
  values ('a0000000-0000-0000-0000-000000000003', 'a0000000-0000-0000-0000-000000000002', 'AAAAAAAA')$$, '23505'),
  'a user can be referred only once');

-- ===========================================================================
-- 7. Notifications, deliveries, devices
-- ===========================================================================
\echo '== notifications =='
select test.become('authenticated', :a);
select test.assert(test.count('select 1 from public.notifications') = 1, 'customer sees only notifications delivered to them');
select test.assert((select title from public.notifications) = 'N1', 'visible notification is theirs');
select test.assert(test.count('select 1 from public.notification_deliveries') = 1, 'customer sees only their own deliveries');
select test.assert(test.throws($$insert into public.notifications (title, body) values ('spam', 'spam')$$, '42501'), 'customer cannot create notifications');
select test.assert(test.throws($$insert into public.notification_deliveries (notification_id, user_id)
  values ('e0000000-0000-0000-0000-000000000002', 'a0000000-0000-0000-0000-000000000001')$$, '42501'),
  'customer cannot create deliveries');
select test.assert(test.affected($$update public.notification_deliveries set status = 'failed'$$) = 0, 'customer cannot modify deliveries');
select test.assert(test.affected($$update public.notification_deliveries set read_at = now()$$) = 0, 'customer cannot set read_at directly (backend does it)');
select test.assert((select read_at is null from public.notification_deliveries), 'read_at is null by default');
select test.assert(test.affected($$delete from public.notifications$$) = 0, 'customer cannot delete notifications');

select test.become('authenticated', :adm);
select test.assert(test.count('select 1 from public.notifications') = 2, 'admin sees all notifications');
select test.assert(test.affected($$insert into public.notifications (title, body, created_by)
  values ('Hello', 'World', 'a0000000-0000-0000-0000-0000000000ad')$$) = 1, 'admin can create a notification');
select test.assert(test.throws($$insert into public.notifications (title, body) values ('', 'x')$$, '23514'), 'empty title rejected');
select test.assert(test.throws($$insert into public.notification_deliveries (notification_id, user_id)
  values ('e0000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-000000000001')$$, '23505'),
  'one delivery per notification and user');

\echo '== devices =='
select test.become('authenticated', :a);
select test.assert(test.count('select 1 from public.user_devices') = 1, 'customer sees only their own devices');
select test.assert(test.affected($$insert into public.user_devices (user_id, platform, push_token)
  values ('a0000000-0000-0000-0000-000000000001', 'ios', 'token-a2')$$) = 1, 'customer can register their own device');
select test.assert(test.throws($$insert into public.user_devices (user_id, platform, push_token)
  values ('a0000000-0000-0000-0000-000000000002', 'ios', 'token-evil')$$, '42501'),
  'customer cannot register a device for someone else');
select test.assert(test.throws($$update public.user_devices set user_id = 'a0000000-0000-0000-0000-000000000002'$$, '42501'),
  'device ownership cannot be reassigned');
select test.assert(test.throws($$update public.user_devices set push_token = 'token-b' where push_token = 'token-a2'$$, '23505'),
  'push token must be unique (cannot take over another user''s token)');
select test.assert(test.affected($$update public.user_devices set push_token = 'token-a3' where push_token = 'token-a2'$$) = 1, 'customer can refresh their own token');
select test.assert(test.affected($$delete from public.user_devices where push_token = 'token-b'$$) = 0, 'customer cannot delete another user''s device');
select test.assert(test.affected($$delete from public.user_devices where push_token = 'token-a3'$$) = 1, 'customer can delete their own device');

-- ===========================================================================
-- 8. Usage events
-- ===========================================================================
\echo '== usage events =='
select test.become('authenticated', :a);
select test.assert(test.count('select 1 from public.usage_events') = 0, 'customer cannot read usage events');
select test.assert(test.throws($$insert into public.usage_events (user_id, event_type) values ('a0000000-0000-0000-0000-000000000001', 'app_open')$$, '42501'),
  'customer cannot write usage events');
select test.become('authenticated', :adm);
select test.assert(test.count('select 1 from public.usage_events') = 1, 'admin can read usage events');
select test.assert(test.throws($$insert into public.usage_events (event_type) values ('app_open')$$, '42501'), 'admin session cannot forge usage events');
select test.become('service_role');
select test.assert(test.affected($$insert into public.usage_events (event_type, platform) values ('app_open', 'ios')$$) = 1, 'service role records usage events');
select test.assert(test.throws($$insert into public.usage_events (event_type) values ('Bad Type!')$$, '23514'), 'event_type format enforced');

-- ===========================================================================
-- 9. Storage
-- ===========================================================================
\echo '== storage =='
select test.assert((select count(*) from storage.buckets where id in ('filter-assets','filter-previews') and not public) = 2,
  'both filter buckets exist and are private');
select test.assert((select allowed_mime_types from storage.buckets where id = 'filter-previews') @> array['image/png'],
  'preview bucket accepts images only');

select test.become('authenticated', :a);
select test.assert(test.count($$select 1 from storage.objects where bucket_id = 'filter-assets'$$) = 1,
  'customer can read the asset of an active filter only');
select test.assert(test.count($$select 1 from storage.objects where bucket_id = 'filter-previews'$$) = 1,
  'customer can read the thumbnail of an active filter only');
select test.assert(test.count($$select 1 from storage.objects where name like 'f0000000-0000-0000-0000-000000000002/%'$$) = 0,
  'assets of an inactive filter are hidden');
select test.assert(test.count($$select 1 from storage.objects where name like 'f0000000-0000-0000-0000-000000000003/%'$$) = 0,
  'assets of a filter in an inactive category are hidden');
select test.assert(test.throws($$insert into storage.objects (bucket_id, name) values ('filter-assets', 'f0000000-0000-0000-0000-000000000001/evil.bin')$$, '42501'),
  'customer cannot upload');
select test.assert(test.affected($$update storage.objects set name = name || 'x'$$) = 0, 'customer cannot modify objects');
select test.assert(test.affected($$delete from storage.objects$$) = 0, 'customer cannot delete objects');

select test.become('authenticated', :adm);
select test.assert(test.count('select 1 from storage.objects') = 5, 'admin can read every filter object');
select test.assert(test.affected($$insert into storage.objects (bucket_id, name) values ('filter-assets', 'f0000000-0000-0000-0000-000000000002/new.bin')$$) = 1,
  'admin can upload');
select test.assert(test.affected($$delete from storage.objects where name = 'f0000000-0000-0000-0000-000000000002/new.bin'$$) = 1, 'admin can delete');

select test.become('authenticated', :iadm);
select test.assert(test.count('select 1 from storage.objects') = 2, 'deactivated admin only gets customer-level storage access (active filter asset + thumbnail)');

-- ===========================================================================
-- 10. Internal functions are not exposed; account deletion cascades
-- ===========================================================================
\echo '== functions & cascade =='
select test.become('authenticated', :a);
select test.assert(test.throws('select public.handle_new_user()', '42501'), 'handle_new_user() is not callable by users');
select test.assert(test.throws('select public.generate_referral_code()', '42501'), 'generate_referral_code() is not callable by users');
select test.assert(test.throws('select public.set_updated_at()', '42501'), 'set_updated_at() is not callable by users');

select test.become('postgres');
delete from auth.users where id = :b;
select test.assert((select count(*) from public.profiles where id = :b) = 0, 'deleting an auth user removes the profile');
select test.assert((select count(*) from public.user_devices where user_id = :b) = 0, 'devices cascade');
select test.assert((select count(*) from public.notification_deliveries where user_id = :b) = 0, 'deliveries cascade');
select test.assert((select count(*) from public.referrals where referred_id = :b) = 0, 'referrals cascade');
select test.assert((select count(*) from public.user_subscriptions where user_id = :b) = 0, 'subscriptions cascade');
select test.assert((select count(*) from public.usage_events where event_type = 'filter_applied' and user_id is null) = 1,
  'usage events are kept (user_id nulled) when the user is deleted');


-- ===========================================================================
-- 11. Admin enhancements: settings, languages, feedback, preferences, avatars
-- ===========================================================================
\echo '== admin enhancements =='
-- app_settings: a single row, admin-only
select test.become('authenticated', :a);
select test.assert(test.count('select 1 from public.app_settings') = 0, 'customer cannot read app settings');
select test.assert(test.affected('update public.app_settings set maintenance_mode = true') = 0, 'customer cannot change app settings');
select test.become('authenticated', :adm);
select test.assert(test.count('select 1 from public.app_settings') = 1, 'admin can read app settings');
select test.assert(test.affected('update public.app_settings set maintenance_mode = true') = 1, 'admin can change app settings');
select test.assert(test.throws('insert into public.app_settings (id) values (2)'), 'app_settings accepts no second row');
select test.assert(test.throws($$update public.app_settings set support_email = 'nope'$$, '23514'), 'app settings reject a malformed email');
select test.assert(test.throws($$update public.app_settings set website_url = 'javascript:alert(1)'$$, '23514'), 'app settings reject a non-http URL');
select test.assert(test.throws($$update public.app_settings set latest_version_ios = '1.2'$$, '23514'), 'app settings reject a malformed version');

-- languages: customers see only active ones; one default only
select test.become('postgres');
insert into public.app_languages (code, name, is_active) values ('fr', 'French', false);
select test.become('authenticated', :a);
select test.assert(test.count('select 1 from public.app_languages') = 1, 'customer sees only active languages');
select test.assert(test.throws($$insert into public.app_languages (code, name) values ('de', 'German')$$, '42501'), 'customer cannot add a language');
select test.become('authenticated', :adm);
select test.assert(test.count('select 1 from public.app_languages') = 2, 'admin sees every language');
select test.assert(test.throws($$update public.app_languages set is_default = true where code = 'fr'$$, '23514'), 'a disabled language cannot be the default');
select test.assert(test.throws($$insert into public.app_languages (code, name, is_default) values ('es', 'Spanish', true)$$, '23505'), 'only one default language is allowed');

-- feedback: customers file and read their own; admins manage
select test.become('authenticated', :a);
select test.assert(test.affected($$insert into public.feedback (user_id, message) values ('a0000000-0000-0000-0000-000000000001', 'Great app')$$) = 1, 'customer can file feedback as themselves');
select test.assert(test.throws($$insert into public.feedback (user_id, message) values ('a0000000-0000-0000-0000-000000000003', 'Pretending')$$, '42501'), 'customer cannot file feedback as someone else');
select test.assert(test.throws($$insert into public.feedback (user_id, message, status) values ('a0000000-0000-0000-0000-000000000001', 'x', 'resolved')$$, '42501'), 'customer cannot file feedback as already resolved');
select test.assert(test.throws($$insert into public.feedback (user_id, message, admin_note) values ('a0000000-0000-0000-0000-000000000001', 'x', 'note')$$, '42501'), 'customer cannot write an admin note');
select test.assert(test.count('select 1 from public.feedback') = 1, 'customer reads their own feedback');
select test.assert(test.affected($$update public.feedback set status = 'closed'$$) = 0, 'customer cannot change feedback status');
select test.assert(test.affected('delete from public.feedback') = 0, 'customer cannot delete feedback');
select test.become('authenticated', :c);
select test.assert(test.count('select 1 from public.feedback') = 0, 'another customer cannot read it');
select test.become('authenticated', :adm);
select test.assert(test.count('select 1 from public.feedback') = 1, 'admin reads all feedback');
select test.assert(test.affected($$update public.feedback set status = 'in_progress'$$) = 1, 'admin can change feedback status');
select test.assert(test.throws($$update public.feedback set status = 'whatever'$$, '23514'), 'feedback status is constrained');
select test.become('postgres');
select test.assert(test.throws($$insert into public.feedback (message) values ('   ')$$, '23514'), 'feedback message cannot be blank');

-- admin_preferences: own row, admins only
select test.become('authenticated', :adm);
select test.assert(test.affected($$insert into public.admin_preferences (user_id, theme) values ('a0000000-0000-0000-0000-0000000000ad', 'dark')$$) = 1, 'admin can save their preferences');
select test.assert(test.throws($$update public.admin_preferences set theme = 'neon'$$, '23514'), 'theme is constrained');
select test.assert(test.throws($$insert into public.admin_preferences (user_id) values ('a0000000-0000-0000-0000-000000000003')$$, '42501'), 'admin cannot write another admin''s preferences');
select test.become('authenticated', :a);
select test.assert(test.count('select 1 from public.admin_preferences') = 0, 'customer cannot read admin preferences');
select test.assert(test.throws($$insert into public.admin_preferences (user_id) values ('a0000000-0000-0000-0000-000000000001')$$, '42501'), 'customer cannot create admin preferences');

-- avatar_path: not editable by the user, and must live in the user's own folder
select test.become('authenticated', :a);
select test.assert(test.throws($$update public.profiles set avatar_path = 'x' where id = 'a0000000-0000-0000-0000-000000000001'$$, '42501'), 'user cannot set avatar_path');
select test.become('postgres');
select test.assert(test.throws($$update public.profiles set avatar_path = 'a0000000-0000-0000-0000-000000000003/p.png' where id = 'a0000000-0000-0000-0000-000000000001'$$, '23514'), 'avatar_path must be inside the owner''s folder');

-- featured filters: flag and timestamp move together
select test.become('postgres');
insert into public.filter_categories (id, name) values ('f0000000-0000-0000-0000-0000000000f1', 'Featured test');
insert into public.filters (id, category_id, name) values ('f0000000-0000-0000-0000-0000000000f2', 'f0000000-0000-0000-0000-0000000000f1', 'F');
select test.assert(test.throws($$update public.filters set is_featured = true where id = 'f0000000-0000-0000-0000-0000000000f2'$$, '23514'), 'featuring requires featured_at');
select test.assert(test.affected($$update public.filters set is_featured = true, featured_at = now() where id = 'f0000000-0000-0000-0000-0000000000f2'$$) = 1, 'a filter can be featured with a timestamp');

-- storage: branding and avatars are admin-only
select test.become('postgres');
insert into storage.objects (bucket_id, name) values ('app-branding', 'logo.png'), ('admin-avatars', 'a0000000-0000-0000-0000-0000000000ad/me.png');
select test.become('authenticated', :a);
select test.assert(test.count($$select 1 from storage.objects where bucket_id in ('app-branding', 'admin-avatars')$$) = 0, 'customers cannot read branding or avatar files');
select test.assert(test.throws($$insert into storage.objects (bucket_id, name) values ('app-branding', 'evil.png')$$, '42501'), 'customers cannot upload branding files');
select test.become('authenticated', :adm);
select test.assert(test.count($$select 1 from storage.objects where bucket_id in ('app-branding', 'admin-avatars')$$) = 2, 'admins can read branding and avatar files');
select test.assert(test.affected($$insert into storage.objects (bucket_id, name) values ('app-branding', 'logo2.png')$$) = 1, 'admins can upload branding files');

-- ---------------------------------------------------------------------------
-- 12. Customer settings: personal details, profile photo, preferences
-- ---------------------------------------------------------------------------
select test.become('postgres');
insert into auth.users (id, email) values ('a0000000-0000-0000-0000-0000000000b9', 'prefs-b@example.test');
select test.assert(test.affected($$insert into public.user_preferences (user_id) values ('a0000000-0000-0000-0000-000000000001'), ('a0000000-0000-0000-0000-0000000000b9')$$) = 2, 'service owner can create preferences rows');

-- profile columns: customers cannot write them from a client session, only the backend can
select test.become('authenticated', :a);
select test.assert(test.throws($$update public.profiles set phone_number = '+91 98765 43210' where id = 'a0000000-0000-0000-0000-000000000001'$$, '42501'), 'customer cannot write phone_number directly');
select test.assert(test.throws($$update public.profiles set date_of_birth = '1990-01-01' where id = 'a0000000-0000-0000-0000-000000000001'$$, '42501'), 'customer cannot write date_of_birth directly');
select test.assert(test.throws($$update public.profiles set photo_path = 'x' where id = 'a0000000-0000-0000-0000-000000000001'$$, '42501'), 'customer cannot set photo_path directly');
select test.assert(test.count($$select 1 from public.profiles where id = 'a0000000-0000-0000-0000-000000000001' and phone_number is null$$) = 1, 'customer can read their own new columns');

select test.become('service_role');
select test.assert(test.affected($$update public.profiles set phone_number = '+91 98765 43210', date_of_birth = '1990-01-01', photo_path = 'a0000000-0000-0000-0000-000000000001/p.jpg' where id = 'a0000000-0000-0000-0000-000000000001'$$) = 1, 'backend can save the details and photo path');
select test.assert(test.throws($$update public.profiles set phone_number = 'call me' where id = 'a0000000-0000-0000-0000-000000000001'$$, '23514'), 'phone_number format is constrained');
select test.assert(test.throws($$update public.profiles set date_of_birth = '1800-01-01' where id = 'a0000000-0000-0000-0000-000000000001'$$, '23514'), 'date_of_birth cannot be before 1900');
select test.assert(test.throws($$update public.profiles set photo_path = 'a0000000-0000-0000-0000-000000000002/p.jpg' where id = 'a0000000-0000-0000-0000-000000000001'$$, '23514'), 'photo_path must be inside the owner''s folder');
select test.assert(test.throws($$update public.profiles set photo_path = 'a0000000-0000-0000-0000-000000000001/' where id = 'a0000000-0000-0000-0000-000000000001'$$, '23514'), 'photo_path needs a file name');

-- user_preferences: own row readable, never writable from a client session
select test.become('authenticated', :a);
select test.assert(test.count('select 1 from public.user_preferences') = 1, 'customer reads only their own preferences');
select test.assert(test.throws($$update public.user_preferences set theme = 'dark'$$, '42501'), 'customer cannot write preferences directly');
select test.assert(test.throws($$insert into public.user_preferences (user_id) values ('a0000000-0000-0000-0000-000000000003')$$, '42501'), 'customer cannot create a preferences row');
select test.assert(test.throws($$delete from public.user_preferences$$, '42501'), 'customer cannot delete preferences');
select test.become('authenticated', :adm);
select test.assert(test.count('select 1 from public.user_preferences') = 0, 'an admin does not read customer preferences through the API role');
select test.become('anon');
select test.assert(test.throws('select 1 from public.user_preferences', '42501'), 'anon has no access to preferences');
select test.become('service_role');
select test.assert(test.throws($$update public.user_preferences set theme = 'neon'$$, '23514'), 'theme is constrained');
select test.assert(test.affected($$update public.user_preferences set theme = 'dark', push_enabled = false where user_id = 'a0000000-0000-0000-0000-000000000001'$$) = 1, 'backend can save preferences');

-- storage: the profile-photos bucket is private, image-only and not directly reachable
select test.become('postgres');
select test.assert(test.count($$select 1 from storage.buckets where id = 'profile-photos' and not public and file_size_limit = 2097152 and allowed_mime_types = array['image/png','image/jpeg','image/webp']$$) = 1, 'profile-photos is private, 2 MiB, images only');
insert into storage.objects (bucket_id, name) values ('profile-photos', 'a0000000-0000-0000-0000-000000000001/p.jpg');
select test.become('authenticated', :a);
select test.assert(test.count($$select 1 from storage.objects where bucket_id = 'profile-photos'$$) = 0, 'a customer cannot read profile photo files directly');
select test.assert(test.throws($$insert into storage.objects (bucket_id, name) values ('profile-photos', 'a0000000-0000-0000-0000-000000000001/own.jpg')$$, '42501'), 'a customer cannot upload to profile-photos directly');
select test.become('authenticated', :adm);
select test.assert(test.count($$select 1 from storage.objects where bucket_id = 'profile-photos'$$) = 0, 'an admin session has no direct access either (the backend signs URLs)');

-- deleting the profile removes the preferences with it
select test.become('postgres');
select test.assert(test.affected($$delete from auth.users where id = 'a0000000-0000-0000-0000-0000000000b9'$$) = 1, 'deleting an auth user succeeds');
select test.assert(test.count($$select 1 from public.user_preferences where user_id = 'a0000000-0000-0000-0000-0000000000b9'$$) = 0, 'preferences are deleted with the account');

\echo ''
\echo 'ALL RLS TESTS PASSED'
rollback;
