-- 20261211100000_admin_enhancements
-- Admin panel enhancements: featured filters, application settings, languages,
-- user feedback / support, admin preferences and admin avatars.
-- Forward-only migration (no destructive statements).
--
-- Everything here is written by the backend (service role) on behalf of an
-- authenticated admin; RLS additionally limits direct access to admins.

-- ---------------------------------------------------------------------------
-- Featured filters (a flag on filters; no separate table to keep in sync)
-- ---------------------------------------------------------------------------
alter table public.filters
  add column is_featured    boolean not null default false,
  add column featured_order integer not null default 0,
  add column featured_at    timestamptz,
  add constraint filters_featured_at_matches_flag
    check (is_featured = (featured_at is not null));

comment on column public.filters.is_featured is
  'Highlighted in the customer app. The backend only lets active filters be featured.';

create index filters_featured_idx on public.filters (featured_order, featured_at) where is_featured;

-- ---------------------------------------------------------------------------
-- Application settings: exactly one row (id = 1).
-- ---------------------------------------------------------------------------
create table public.app_settings (
  id                          smallint primary key default 1,
  app_name                    text not null default 'Snap Filter',
  logo_path                   text,   -- bucket: app-branding
  support_email               text,
  website_url                 text,
  facebook_url                text,
  instagram_url               text,
  twitter_url                 text,
  youtube_url                 text,
  terms_url                   text,
  privacy_url                 text,
  maintenance_mode            boolean not null default false,
  maintenance_message         text,
  min_supported_version_android text,
  min_supported_version_ios     text,
  latest_version_android      text,
  latest_version_ios          text,
  force_update                boolean not null default false,
  update_message              text,
  store_url_android           text,
  store_url_ios               text,
  updated_by                  uuid references public.profiles (id) on delete set null,
  updated_at                  timestamptz not null default now(),

  constraint app_settings_singleton check (id = 1),
  constraint app_settings_name_length check (char_length(btrim(app_name)) between 1 and 100),
  constraint app_settings_support_email_format
    check (support_email is null or support_email ~ '^[^@\s]+@[^@\s]+\.[^@\s]+$'),
  constraint app_settings_urls_format check (
    coalesce(website_url, 'https://x')   ~ '^https?://[^\s]+$' and
    coalesce(facebook_url, 'https://x')  ~ '^https?://[^\s]+$' and
    coalesce(instagram_url, 'https://x') ~ '^https?://[^\s]+$' and
    coalesce(twitter_url, 'https://x')   ~ '^https?://[^\s]+$' and
    coalesce(youtube_url, 'https://x')   ~ '^https?://[^\s]+$' and
    coalesce(terms_url, 'https://x')     ~ '^https?://[^\s]+$' and
    coalesce(privacy_url, 'https://x')   ~ '^https?://[^\s]+$' and
    coalesce(store_url_android, 'https://x') ~ '^https?://[^\s]+$' and
    coalesce(store_url_ios, 'https://x')     ~ '^https?://[^\s]+$'
  ),
  constraint app_settings_versions_format check (
    coalesce(min_supported_version_android, '1.0.0') ~ '^[0-9]{1,4}\.[0-9]{1,4}\.[0-9]{1,4}$' and
    coalesce(min_supported_version_ios, '1.0.0')     ~ '^[0-9]{1,4}\.[0-9]{1,4}\.[0-9]{1,4}$' and
    coalesce(latest_version_android, '1.0.0')        ~ '^[0-9]{1,4}\.[0-9]{1,4}\.[0-9]{1,4}$' and
    coalesce(latest_version_ios, '1.0.0')            ~ '^[0-9]{1,4}\.[0-9]{1,4}\.[0-9]{1,4}$'
  ),
  constraint app_settings_message_length check (
    char_length(coalesce(maintenance_message, '')) <= 500 and char_length(coalesce(update_message, '')) <= 500
  )
);

comment on table public.app_settings is
  'Single row (id = 1) of customer-app configuration. Read publicly only through the backend GET /app/config.';

-- Defaults only: no invented values beyond the app name.
insert into public.app_settings (id) values (1);

-- ---------------------------------------------------------------------------
-- App languages (what the customer app offers in its language picker)
-- ---------------------------------------------------------------------------
create table public.app_languages (
  code        text primary key,
  name        text not null,
  native_name text,
  is_active   boolean not null default true,
  is_default  boolean not null default false,
  sort_order  integer not null default 0,
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now(),

  constraint app_languages_code_format check (code ~ '^[a-z]{2,3}(-[A-Za-z0-9]{2,8})?$'),
  constraint app_languages_name_length check (char_length(btrim(name)) between 1 and 100),
  constraint app_languages_native_name_length check (native_name is null or char_length(btrim(native_name)) between 1 and 100),
  constraint app_languages_default_is_active check (not is_default or is_active)
);

create unique index app_languages_single_default on public.app_languages (is_default) where is_default;
create index app_languages_sort_idx on public.app_languages (sort_order, name);

create trigger app_languages_set_updated_at
  before update on public.app_languages
  for each row execute function public.set_updated_at();

-- English is the language every profile already defaults to (profiles.language_code).
insert into public.app_languages (code, name, native_name, is_default, sort_order)
values ('en', 'English', 'English', true, 0);

-- ---------------------------------------------------------------------------
-- User feedback and support requests
-- ---------------------------------------------------------------------------
create table public.feedback (
  id          uuid primary key default gen_random_uuid(),
  user_id     uuid references public.profiles (id) on delete set null,
  contact_email text,
  type        text not null default 'feedback',
  subject     text,
  message     text not null,
  status      text not null default 'open',
  admin_note  text,
  platform    public.app_platform,
  app_version text,
  resolved_at timestamptz,
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now(),

  constraint feedback_type_valid check (type in ('feedback', 'bug', 'suggestion', 'support', 'other')),
  constraint feedback_status_valid check (status in ('open', 'in_progress', 'resolved', 'closed')),
  constraint feedback_subject_length check (subject is null or char_length(btrim(subject)) between 1 and 150),
  constraint feedback_message_length check (char_length(btrim(message)) between 1 and 4000),
  constraint feedback_note_length check (admin_note is null or char_length(admin_note) <= 2000),
  constraint feedback_app_version_length check (app_version is null or char_length(app_version) <= 30)
);

create index feedback_status_created_idx on public.feedback (status, created_at desc);
create index feedback_created_idx on public.feedback (created_at desc);
create index feedback_user_idx on public.feedback (user_id) where user_id is not null;

create trigger feedback_set_updated_at
  before update on public.feedback
  for each row execute function public.set_updated_at();

-- ---------------------------------------------------------------------------
-- Admin preferences (theme + notification choices), one row per admin
-- ---------------------------------------------------------------------------
create table public.admin_preferences (
  user_id                 uuid primary key references public.profiles (id) on delete cascade,
  theme                   text not null default 'system',
  in_app_new_users        boolean not null default true,
  in_app_feedback         boolean not null default true,
  in_app_subscriptions    boolean not null default true,
  in_app_referrals        boolean not null default true,
  in_app_important_alerts boolean not null default true,
  email_enabled           boolean not null default false,
  email_new_users         boolean not null default false,
  email_feedback          boolean not null default false,
  email_subscriptions     boolean not null default false,
  email_important_alerts  boolean not null default false,
  updated_at              timestamptz not null default now(),

  constraint admin_preferences_theme_valid check (theme in ('light', 'dark', 'system'))
);

create trigger admin_preferences_set_updated_at
  before update on public.admin_preferences
  for each row execute function public.set_updated_at();

-- ---------------------------------------------------------------------------
-- Admin profile picture. Not in the authenticated role's column grant, so
-- customers cannot set it; the backend (service role) writes it.
-- ---------------------------------------------------------------------------
alter table public.profiles
  add column avatar_path text,
  add constraint profiles_avatar_path_prefix check (avatar_path is null or avatar_path like id::text || '/_%');

comment on column public.profiles.avatar_path is 'Path inside the admin-avatars bucket: <user_id>/<file>.';

-- ---------------------------------------------------------------------------
-- Privileges and RLS: admins only (the backend uses the service role).
-- Feedback: customers may also file and read their own entries.
-- ---------------------------------------------------------------------------
alter table public.app_settings enable row level security;
alter table public.app_languages enable row level security;
alter table public.feedback enable row level security;
alter table public.admin_preferences enable row level security;

revoke all on public.app_settings, public.app_languages, public.feedback, public.admin_preferences
  from anon, authenticated;
grant select, update on public.app_settings to authenticated;
grant select, insert, update, delete on public.app_languages to authenticated;
grant select, insert, update, delete on public.feedback to authenticated;
grant select, insert, update, delete on public.admin_preferences to authenticated;
grant all on public.app_settings, public.app_languages, public.feedback, public.admin_preferences to service_role;

create policy app_settings_admin_select on public.app_settings
  for select to authenticated using ((select public.is_admin()));
create policy app_settings_admin_update on public.app_settings
  for update to authenticated
  using ((select public.is_admin())) with check ((select public.is_admin()));

create policy app_languages_select on public.app_languages
  for select to authenticated using (is_active or (select public.is_admin()));
create policy app_languages_admin_insert on public.app_languages
  for insert to authenticated with check ((select public.is_admin()));
create policy app_languages_admin_update on public.app_languages
  for update to authenticated
  using ((select public.is_admin())) with check ((select public.is_admin()));
create policy app_languages_admin_delete on public.app_languages
  for delete to authenticated using ((select public.is_admin()));

create policy feedback_select on public.feedback
  for select to authenticated
  using (user_id = (select auth.uid()) or (select public.is_admin()));
-- A customer can only file feedback as themselves, always open and without admin fields.
create policy feedback_insert_own on public.feedback
  for insert to authenticated
  with check (user_id = (select auth.uid()) and status = 'open' and admin_note is null and resolved_at is null);
create policy feedback_admin_update on public.feedback
  for update to authenticated
  using ((select public.is_admin())) with check ((select public.is_admin()));
create policy feedback_admin_delete on public.feedback
  for delete to authenticated using ((select public.is_admin()));

create policy admin_preferences_own_or_admin on public.admin_preferences
  for all to authenticated
  using (user_id = (select auth.uid()) and (select public.is_admin()))
  with check (user_id = (select auth.uid()) and (select public.is_admin()));

-- ---------------------------------------------------------------------------
-- Storage: branding logo and admin avatars (private buckets, images only)
--   app-branding   <file>             app logo
--   admin-avatars  <user_id>/<file>   admin profile pictures
-- ---------------------------------------------------------------------------
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values
  ('app-branding',  'app-branding',  false, 2097152, array['image/png', 'image/jpeg', 'image/webp', 'image/svg+xml']),
  ('admin-avatars', 'admin-avatars', false, 2097152, array['image/png', 'image/jpeg', 'image/webp'])
on conflict (id) do update
  set public             = excluded.public,
      file_size_limit    = excluded.file_size_limit,
      allowed_mime_types = excluded.allowed_mime_types;

create policy "admin media: read"
  on storage.objects for select to authenticated
  using (bucket_id in ('app-branding', 'admin-avatars') and (select public.is_admin()));

create policy "admin media: upload"
  on storage.objects for insert to authenticated
  with check (bucket_id in ('app-branding', 'admin-avatars') and (select public.is_admin()));

create policy "admin media: update"
  on storage.objects for update to authenticated
  using (bucket_id in ('app-branding', 'admin-avatars') and (select public.is_admin()))
  with check (bucket_id in ('app-branding', 'admin-avatars') and (select public.is_admin()));

create policy "admin media: delete"
  on storage.objects for delete to authenticated
  using (bucket_id in ('app-branding', 'admin-avatars') and (select public.is_admin()));
