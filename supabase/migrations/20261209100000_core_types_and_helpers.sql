-- 20261209100000_core_types_and_helpers
-- Shared enum types and the generic updated_at trigger function.
-- Forward-only migration (no destructive statements).

-- ---------------------------------------------------------------------------
-- Enum types
-- ---------------------------------------------------------------------------
create type public.user_role as enum ('customer', 'admin');

-- Mobile platforms the app ships on (devices, store purchases, usage events).
create type public.app_platform as enum ('android', 'ios');

-- 'active'    : valid and renewing
-- 'cancelled' : will not renew, but stays valid until expires_at
-- 'expired'   : no longer valid
create type public.subscription_status as enum ('active', 'cancelled', 'expired');

create type public.delivery_status as enum ('pending', 'sent', 'failed');

-- ---------------------------------------------------------------------------
-- Generic trigger: keep updated_at current
-- ---------------------------------------------------------------------------
create function public.set_updated_at()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  new.updated_at := now();
  return new;
end;
$$;

revoke all on function public.set_updated_at() from public, anon, authenticated;
