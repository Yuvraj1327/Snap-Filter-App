-- 20261209100100_profiles_and_auth
-- profiles table (1:1 with auth.users), admin helper, signup trigger, and the
-- protections that stop users from escalating their own privileges.

-- ---------------------------------------------------------------------------
-- Referral code generator (8 uppercase hex chars, unique)
-- ---------------------------------------------------------------------------
create function public.generate_referral_code()
returns text
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  candidate text;
begin
  loop
    candidate := upper(substr(replace(gen_random_uuid()::text, '-', ''), 1, 8));
    exit when not exists (
      select 1 from public.profiles where referral_code = candidate
    );
  end loop;
  return candidate;
end;
$$;

-- Not callable through the public API; only used as a column default.
revoke all on function public.generate_referral_code() from public, anon, authenticated;
grant execute on function public.generate_referral_code() to service_role;

-- ---------------------------------------------------------------------------
-- profiles
-- ---------------------------------------------------------------------------
create table public.profiles (
  id            uuid primary key references auth.users (id) on delete cascade,
  email         text,
  full_name     text,
  language_code text not null default 'en',
  role          public.user_role not null default 'customer',
  is_active     boolean not null default true,
  referral_code text not null unique default public.generate_referral_code(),
  created_at    timestamptz not null default now(),
  updated_at    timestamptz not null default now(),

  constraint profiles_language_code_format
    check (language_code ~ '^[a-z]{2,3}(-[A-Za-z0-9]{2,8})?$'),
  constraint profiles_referral_code_format
    check (referral_code ~ '^[A-Z0-9]{6,12}$'),
  constraint profiles_full_name_length
    check (full_name is null or char_length(full_name) between 1 and 100)
);

comment on table public.profiles is
  'One row per auth user. role/is_active/referral_code/email are protected: only the service role (backend) or the DB owner can change them.';
comment on column public.profiles.role is
  'customer | admin. Never derived from client-supplied metadata.';
comment on column public.profiles.email is
  'Copy of auth.users.email, kept in sync by trigger, so admin user lists need no auth-schema access.';
comment on column public.profiles.is_active is
  'false = account disabled by an admin; disabled admins lose admin rights.';

create index profiles_created_at_idx on public.profiles (created_at desc);
create index profiles_email_lower_idx on public.profiles (lower(email));
create index profiles_admin_idx on public.profiles (id) where role = 'admin';

create trigger profiles_set_updated_at
  before update on public.profiles
  for each row execute function public.set_updated_at();

-- ---------------------------------------------------------------------------
-- Admin check used by every admin RLS policy.
-- SECURITY DEFINER so it can read profiles without recursing into profiles RLS.
-- Reads the database (not JWT claims) so role changes apply immediately.
-- ---------------------------------------------------------------------------
create function public.is_admin()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from public.profiles p
    where p.id = (select auth.uid())
      and p.role = 'admin'
      and p.is_active
  );
$$;

revoke all on function public.is_admin() from public, anon;
grant execute on function public.is_admin() to authenticated, service_role;

-- ---------------------------------------------------------------------------
-- Protected columns: block privilege escalation from end-user sessions.
-- Column-level GRANTs below already prevent it; this trigger is defence in
-- depth in case grants are ever widened by mistake.
-- ---------------------------------------------------------------------------
create function public.guard_profile_protected_columns()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if current_user in ('anon', 'authenticated') and (
       new.id            is distinct from old.id
    or new.email         is distinct from old.email
    or new.role          is distinct from old.role
    or new.is_active     is distinct from old.is_active
    or new.referral_code is distinct from old.referral_code
    or new.created_at    is distinct from old.created_at
  ) then
    raise exception 'Protected profile columns can only be changed by the service role.'
      using errcode = '42501';
  end if;
  return new;
end;
$$;

revoke all on function public.guard_profile_protected_columns() from public, anon, authenticated;

create trigger profiles_guard_protected_columns
  before update on public.profiles
  for each row execute function public.guard_profile_protected_columns();

-- ---------------------------------------------------------------------------
-- Auto-create a CUSTOMER profile for every new auth user.
-- The role is always 'customer': raw_user_meta_data is client-controlled and
-- is never used for role, activation or referral code.
-- ---------------------------------------------------------------------------
create function public.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  meta_language text := new.raw_user_meta_data ->> 'language_code';
  meta_name     text := nullif(btrim(new.raw_user_meta_data ->> 'full_name'), '');
begin
  insert into public.profiles (id, email, full_name, language_code)
  values (
    new.id,
    new.email,
    left(meta_name, 100),
    case
      when meta_language ~ '^[a-z]{2,3}(-[A-Za-z0-9]{2,8})?$' then meta_language
      else 'en'
    end
  )
  on conflict (id) do nothing;
  return new;
end;
$$;

revoke all on function public.handle_new_user() from public, anon, authenticated;

create trigger on_auth_user_created
  after insert on auth.users
  for each row execute function public.handle_new_user();

-- Keep profiles.email in sync when the auth email changes.
create function public.sync_profile_email()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  update public.profiles set email = new.email where id = new.id;
  return new;
end;
$$;

revoke all on function public.sync_profile_email() from public, anon, authenticated;

create trigger on_auth_user_email_changed
  after update of email on auth.users
  for each row
  when (old.email is distinct from new.email)
  execute function public.sync_profile_email();

-- Backfill profiles for auth users that pre-date this migration (idempotent).
insert into public.profiles (id, email)
select u.id, u.email
from auth.users u
on conflict (id) do nothing;

-- ---------------------------------------------------------------------------
-- Privileges and Row Level Security
-- ---------------------------------------------------------------------------
alter table public.profiles enable row level security;

revoke all on public.profiles from anon, authenticated;
grant select on public.profiles to authenticated;
-- Users may edit only their own non-sensitive fields (column-level grant).
grant update (full_name, language_code) on public.profiles to authenticated;
grant all on public.profiles to service_role;

create policy profiles_select_own_or_admin on public.profiles
  for select to authenticated
  using (id = (select auth.uid()) or (select public.is_admin()));

create policy profiles_update_own on public.profiles
  for update to authenticated
  using (id = (select auth.uid()))
  with check (id = (select auth.uid()));
