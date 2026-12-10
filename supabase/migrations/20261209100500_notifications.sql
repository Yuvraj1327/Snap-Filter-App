-- 20261209100500_notifications
-- notifications (admin-authored messages), notification_deliveries (one row per
-- recipient) and user_devices (push tokens). The push provider is not assumed:
-- push_token is an opaque string.

-- ---------------------------------------------------------------------------
-- user_devices
-- ---------------------------------------------------------------------------
create table public.user_devices (
  id         uuid primary key default gen_random_uuid(),
  user_id    uuid not null references public.profiles (id) on delete cascade,
  platform   public.app_platform not null,
  push_token text not null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),

  constraint user_devices_push_token_unique unique (push_token),
  constraint user_devices_push_token_length check (char_length(push_token) between 1 and 4096)
);

create index user_devices_user_idx on public.user_devices (user_id);

create trigger user_devices_set_updated_at
  before update on public.user_devices
  for each row execute function public.set_updated_at();

-- ---------------------------------------------------------------------------
-- notifications
-- ---------------------------------------------------------------------------
create table public.notifications (
  id         uuid primary key default gen_random_uuid(),
  title      text not null,
  body       text not null,
  created_by uuid references public.profiles (id) on delete set null,
  sent_at    timestamptz,
  created_at timestamptz not null default now(),

  constraint notifications_title_length check (char_length(btrim(title)) between 1 and 200),
  constraint notifications_body_length check (char_length(btrim(body)) between 1 and 2000)
);

create index notifications_created_at_idx on public.notifications (created_at desc);
create index notifications_created_by_idx on public.notifications (created_by) where created_by is not null;

-- ---------------------------------------------------------------------------
-- notification_deliveries
-- ---------------------------------------------------------------------------
create table public.notification_deliveries (
  id              uuid primary key default gen_random_uuid(),
  notification_id uuid not null references public.notifications (id) on delete cascade,
  user_id         uuid not null references public.profiles (id) on delete cascade,
  status          public.delivery_status not null default 'pending',
  error_message   text,
  sent_at         timestamptz,
  created_at      timestamptz not null default now(),

  constraint notification_deliveries_unique unique (notification_id, user_id)
);

create index notification_deliveries_user_idx
  on public.notification_deliveries (user_id, created_at desc);
create index notification_deliveries_notification_status_idx
  on public.notification_deliveries (notification_id, status);

-- ---------------------------------------------------------------------------
-- Privileges and RLS
-- ---------------------------------------------------------------------------
alter table public.user_devices enable row level security;
alter table public.notifications enable row level security;
alter table public.notification_deliveries enable row level security;

revoke all on public.user_devices, public.notifications, public.notification_deliveries
  from anon, authenticated;
grant all on public.user_devices, public.notifications, public.notification_deliveries
  to service_role;

-- user_devices: users manage only their own tokens. user_id cannot be changed
-- afterwards (column-level grant), so a row cannot be handed to another user.
grant select, insert, delete on public.user_devices to authenticated;
grant update (platform, push_token) on public.user_devices to authenticated;

create policy user_devices_select_own on public.user_devices
  for select to authenticated
  using (user_id = (select auth.uid()));

create policy user_devices_insert_own on public.user_devices
  for insert to authenticated
  with check (user_id = (select auth.uid()));

create policy user_devices_update_own on public.user_devices
  for update to authenticated
  using (user_id = (select auth.uid()))
  with check (user_id = (select auth.uid()));

create policy user_devices_delete_own on public.user_devices
  for delete to authenticated
  using (user_id = (select auth.uid()));

-- notifications: admins manage; a customer can read only notifications that
-- were delivered to them.
grant select, insert, update, delete on public.notifications to authenticated;

create policy notifications_select on public.notifications
  for select to authenticated
  using (
    (select public.is_admin())
    or exists (
      select 1 from public.notification_deliveries d
      where d.notification_id = notifications.id
        and d.user_id = (select auth.uid())
    )
  );

create policy notifications_admin_insert on public.notifications
  for insert to authenticated
  with check ((select public.is_admin()));

create policy notifications_admin_update on public.notifications
  for update to authenticated
  using ((select public.is_admin()))
  with check ((select public.is_admin()));

create policy notifications_admin_delete on public.notifications
  for delete to authenticated
  using ((select public.is_admin()));

-- notification_deliveries: users read their own; only admins write.
grant select, insert, update, delete on public.notification_deliveries to authenticated;

create policy notification_deliveries_select on public.notification_deliveries
  for select to authenticated
  using (user_id = (select auth.uid()) or (select public.is_admin()));

create policy notification_deliveries_admin_insert on public.notification_deliveries
  for insert to authenticated
  with check ((select public.is_admin()));

create policy notification_deliveries_admin_update on public.notification_deliveries
  for update to authenticated
  using ((select public.is_admin()))
  with check ((select public.is_admin()));

create policy notification_deliveries_admin_delete on public.notification_deliveries
  for delete to authenticated
  using ((select public.is_admin()));
