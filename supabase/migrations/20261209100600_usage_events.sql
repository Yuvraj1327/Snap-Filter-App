-- 20261209100600_usage_events
-- Append-only usage log feeding the admin usage/download reports.
-- Written by the backend (service role); readable by admins only.

create table public.usage_events (
  id         bigint generated always as identity primary key,
  user_id    uuid references public.profiles (id) on delete set null,
  event_type text not null,
  filter_id  uuid references public.filters (id) on delete set null,
  platform   public.app_platform,
  metadata   jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now(),

  -- Free-form but constrained, so new event types need no migration.
  -- Suggested names: app_open, signup, filter_applied, photo_captured.
  constraint usage_events_event_type_format check (event_type ~ '^[a-z][a-z0-9_]{1,49}$'),
  constraint usage_events_metadata_is_object check (jsonb_typeof(metadata) = 'object')
);

comment on table public.usage_events is
  'user_id and filter_id are set to null (not deleted) when the user/filter is removed, so historical totals survive.';

create index usage_events_created_at_idx on public.usage_events (created_at desc);
create index usage_events_type_created_idx on public.usage_events (event_type, created_at desc);
create index usage_events_user_idx on public.usage_events (user_id) where user_id is not null;
create index usage_events_filter_idx on public.usage_events (filter_id) where filter_id is not null;

alter table public.usage_events enable row level security;

revoke all on public.usage_events from anon, authenticated;
grant select on public.usage_events to authenticated;
grant all on public.usage_events to service_role;

-- No insert/update/delete policies for clients: events cannot be forged or
-- altered from an app or admin session.
create policy usage_events_admin_select on public.usage_events
  for select to authenticated
  using ((select public.is_admin()));
