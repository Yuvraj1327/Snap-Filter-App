-- 20261209110000_notification_read_state
-- Step 3 needs "mark notification as read". Adds read state to deliveries.
-- Customers still have no write policy on this table: the backend sets read_at
-- (service role) after verifying the delivery belongs to the caller.

alter table public.notification_deliveries
  add column read_at timestamptz;

-- Fast unread counts / unread-only inbox queries.
create index notification_deliveries_user_unread_idx
  on public.notification_deliveries (user_id)
  where read_at is null;
