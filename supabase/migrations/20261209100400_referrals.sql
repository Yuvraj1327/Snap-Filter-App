-- 20261209100400_referrals
-- Referrer/referred relationships. Each user's own invite code lives in
-- profiles.referral_code (generated automatically). Rows here are created by
-- the backend (service role) when a new user redeems a code.

create table public.referrals (
  id                  uuid primary key default gen_random_uuid(),
  referrer_id         uuid not null references public.profiles (id) on delete cascade,
  referred_id         uuid not null references public.profiles (id) on delete cascade,
  referral_code_used  text not null,
  created_at          timestamptz not null default now(),

  -- A user can be referred at most once, and never by themselves.
  constraint referrals_referred_unique unique (referred_id),
  constraint referrals_no_self_referral check (referrer_id <> referred_id),
  constraint referrals_code_format check (referral_code_used ~ '^[A-Z0-9]{6,12}$')
);

create index referrals_referrer_idx on public.referrals (referrer_id, created_at desc);

alter table public.referrals enable row level security;

revoke all on public.referrals from anon, authenticated;
grant select, insert, update, delete on public.referrals to authenticated;
grant all on public.referrals to service_role;

-- Users see referrals they are part of; admins see all; only admins write.
create policy referrals_select on public.referrals
  for select to authenticated
  using (
    referrer_id = (select auth.uid())
    or referred_id = (select auth.uid())
    or (select public.is_admin())
  );

create policy referrals_admin_insert on public.referrals
  for insert to authenticated
  with check ((select public.is_admin()));

create policy referrals_admin_update on public.referrals
  for update to authenticated
  using ((select public.is_admin()))
  with check ((select public.is_admin()));

create policy referrals_admin_delete on public.referrals
  for delete to authenticated
  using ((select public.is_admin()));
