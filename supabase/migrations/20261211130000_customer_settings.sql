-- 20261211130000_customer_settings
-- Customer app Settings: optional personal details, profile photo and saved preferences.
-- Forward-only and additive (no DROP, no data rewrite). Admin settings
-- (app_settings, admin_preferences, admin-avatars) are separate and untouched.
--
-- All writes go through the backend (service role) so it can validate them; RLS lets a
-- customer read only their own rows, as a safety net.

-- ---------------------------------------------------------------------------
-- Optional personal details and the profile photo on profiles.
-- The authenticated role keeps its column-level UPDATE grant of
-- (full_name, language_code) only: the new columns cannot be written from a
-- client session, and a customer can read only their own row (profiles RLS).
-- ---------------------------------------------------------------------------
alter table public.profiles
  add column phone_number  text,
  add column date_of_birth date,
  add column photo_path    text,
  add constraint profiles_phone_number_format
    check (phone_number is null or phone_number ~ '^\+?[0-9][0-9 ()-]{4,19}$'),
  add constraint profiles_date_of_birth_range
    check (date_of_birth is null or date_of_birth >= date '1900-01-01'),
  add constraint profiles_photo_path_prefix
    check (photo_path is null or photo_path like id::text || '/_%');

comment on column public.profiles.phone_number is 'Optional contact number the customer chose to add.';
comment on column public.profiles.date_of_birth is 'Optional. The backend rejects future dates.';
comment on column public.profiles.photo_path is
  'Path inside the profile-photos bucket: <user_id>/<file>. Customers only; admin pictures use avatar_path.';

-- ---------------------------------------------------------------------------
-- Saved customer preferences (one row per customer, created on first use).
-- ---------------------------------------------------------------------------
create table public.user_preferences (
  user_id      uuid primary key references public.profiles (id) on delete cascade,
  theme        text not null default 'system',
  push_enabled boolean not null default true,
  updated_at   timestamptz not null default now(),

  constraint user_preferences_theme_valid check (theme in ('light', 'dark', 'system'))
);

comment on table public.user_preferences is
  'Customer app preferences. Separate from admin_preferences. push_enabled=false stops push delivery; the in-app inbox still shows the message.';

create trigger user_preferences_set_updated_at
  before update on public.user_preferences
  for each row execute function public.set_updated_at();

alter table public.user_preferences enable row level security;

revoke all on public.user_preferences from anon, authenticated;
grant select on public.user_preferences to authenticated;
grant all on public.user_preferences to service_role;

create policy user_preferences_select_own on public.user_preferences
  for select to authenticated using (user_id = (select auth.uid()));

-- ---------------------------------------------------------------------------
-- Storage: customer profile photos (private, images only, <user_id>/<file>).
-- No policy for anon/authenticated: the backend issues signed upload and
-- download URLs after checking the caller, exactly like the other buckets.
-- ---------------------------------------------------------------------------
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('profile-photos', 'profile-photos', false, 2097152, array['image/png', 'image/jpeg', 'image/webp'])
on conflict (id) do update
  set public             = excluded.public,
      file_size_limit    = excluded.file_size_limit,
      allowed_mime_types = excluded.allowed_mime_types;
