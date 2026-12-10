-- 20261209100300_subscriptions
-- subscription_plans and user_subscriptions, with RLS.
-- Provider-neutral: no payment provider is assumed. Store identifiers are
-- optional and only describe the Google Play / App Store product ids.
-- No plans are seeded.

-- ---------------------------------------------------------------------------
-- subscription_plans
-- ---------------------------------------------------------------------------
create table public.subscription_plans (
  id                 uuid primary key default gen_random_uuid(),
  name               text not null,
  description        text,
  price_amount       numeric(10, 2) not null,
  currency_code      char(3) not null,
  duration_days      integer not null,
  android_product_id text,
  ios_product_id     text,
  sort_order         integer not null default 0,
  is_active          boolean not null default true,
  created_at         timestamptz not null default now(),
  updated_at         timestamptz not null default now(),

  constraint subscription_plans_name_length check (char_length(btrim(name)) between 1 and 100),
  constraint subscription_plans_price_nonnegative check (price_amount >= 0),
  constraint subscription_plans_currency_format check (currency_code ~ '^[A-Z]{3}$'),
  constraint subscription_plans_duration_positive check (duration_days > 0)
);

comment on column public.subscription_plans.price_amount is
  'Reference/display price. The authoritative price is the one configured in the store.';

create unique index subscription_plans_name_lower_key on public.subscription_plans (lower(name));
create unique index subscription_plans_android_product_key
  on public.subscription_plans (android_product_id) where android_product_id is not null;
create unique index subscription_plans_ios_product_key
  on public.subscription_plans (ios_product_id) where ios_product_id is not null;
create index subscription_plans_active_sort_idx on public.subscription_plans (is_active, sort_order);

create trigger subscription_plans_set_updated_at
  before update on public.subscription_plans
  for each row execute function public.set_updated_at();

-- ---------------------------------------------------------------------------
-- user_subscriptions
-- platform + store_transaction_id are both set for store purchases and both
-- null for subscriptions granted manually by an admin.
-- ---------------------------------------------------------------------------
create table public.user_subscriptions (
  id                   uuid primary key default gen_random_uuid(),
  user_id              uuid not null references public.profiles (id) on delete cascade,
  plan_id              uuid not null references public.subscription_plans (id) on delete restrict,
  status               public.subscription_status not null default 'active',
  platform             public.app_platform,
  store_transaction_id text,
  starts_at            timestamptz not null,
  expires_at           timestamptz not null,
  cancelled_at         timestamptz,
  created_at           timestamptz not null default now(),
  updated_at           timestamptz not null default now(),

  constraint user_subscriptions_validity check (expires_at > starts_at),
  constraint user_subscriptions_store_ref_pair
    check ((platform is null) = (store_transaction_id is null)),
  constraint user_subscriptions_store_ref_length
    check (store_transaction_id is null or char_length(store_transaction_id) between 1 and 255)
);

comment on table public.user_subscriptions is
  'Valid right now = status in (active, cancelled) AND starts_at <= now() < expires_at. Written only by the backend (service role) or admins; users can never grant themselves a subscription.';

create unique index user_subscriptions_store_txn_key
  on public.user_subscriptions (platform, store_transaction_id)
  where store_transaction_id is not null;
create index user_subscriptions_user_status_idx on public.user_subscriptions (user_id, status);
create index user_subscriptions_plan_idx on public.user_subscriptions (plan_id);
create index user_subscriptions_expires_idx on public.user_subscriptions (expires_at);

create trigger user_subscriptions_set_updated_at
  before update on public.user_subscriptions
  for each row execute function public.set_updated_at();

-- ---------------------------------------------------------------------------
-- Privileges and RLS
-- ---------------------------------------------------------------------------
alter table public.subscription_plans enable row level security;
alter table public.user_subscriptions enable row level security;

revoke all on public.subscription_plans, public.user_subscriptions from anon, authenticated;
grant select, insert, update, delete on public.subscription_plans, public.user_subscriptions to authenticated;
grant all on public.subscription_plans, public.user_subscriptions to service_role;

-- Plans: customers see active plans; admins manage all.
create policy subscription_plans_select on public.subscription_plans
  for select to authenticated
  using (is_active or (select public.is_admin()));

create policy subscription_plans_admin_insert on public.subscription_plans
  for insert to authenticated
  with check ((select public.is_admin()));

create policy subscription_plans_admin_update on public.subscription_plans
  for update to authenticated
  using ((select public.is_admin()))
  with check ((select public.is_admin()));

create policy subscription_plans_admin_delete on public.subscription_plans
  for delete to authenticated
  using ((select public.is_admin()));

-- User subscriptions: read own; only admins write (customers have no write policy).
create policy user_subscriptions_select on public.user_subscriptions
  for select to authenticated
  using (user_id = (select auth.uid()) or (select public.is_admin()));

create policy user_subscriptions_admin_insert on public.user_subscriptions
  for insert to authenticated
  with check ((select public.is_admin()));

create policy user_subscriptions_admin_update on public.user_subscriptions
  for update to authenticated
  using ((select public.is_admin()))
  with check ((select public.is_admin()));

create policy user_subscriptions_admin_delete on public.user_subscriptions
  for delete to authenticated
  using ((select public.is_admin()));
