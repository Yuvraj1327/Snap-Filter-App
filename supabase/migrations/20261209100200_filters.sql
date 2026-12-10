-- 20261209100200_filters
-- filter_categories and filters, with RLS.
-- No filter rows are seeded: the 150 real filters are added by admins once the
-- assets exist.

-- ---------------------------------------------------------------------------
-- filter_categories
-- ---------------------------------------------------------------------------
create table public.filter_categories (
  id          uuid primary key default gen_random_uuid(),
  name        text not null,
  description text,
  sort_order  integer not null default 0,
  is_active   boolean not null default true,
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now(),

  constraint filter_categories_name_length check (char_length(btrim(name)) between 1 and 100)
);

create unique index filter_categories_name_lower_key on public.filter_categories (lower(name));
create index filter_categories_active_sort_idx on public.filter_categories (is_active, sort_order);

create trigger filter_categories_set_updated_at
  before update on public.filter_categories
  for each row execute function public.set_updated_at();

-- ---------------------------------------------------------------------------
-- filters
-- Storage paths are relative to their bucket and must start with the filter
-- id: '<filter_id>/<file>'. The storage policies rely on this convention.
-- The asset format is intentionally not modelled (AR SDK not chosen yet).
-- ---------------------------------------------------------------------------
create table public.filters (
  id             uuid primary key default gen_random_uuid(),
  category_id    uuid not null references public.filter_categories (id) on delete restrict,
  name           text not null,
  description    text,
  asset_path     text,   -- bucket: filter-assets
  thumbnail_path text,   -- bucket: filter-previews (grid thumbnail)
  preview_path   text,   -- bucket: filter-previews (larger preview image)
  sort_order     integer not null default 0,
  is_active      boolean not null default false,
  created_at     timestamptz not null default now(),
  updated_at     timestamptz not null default now(),

  constraint filters_name_length check (char_length(btrim(name)) between 1 and 100),
  constraint filters_asset_path_prefix
    check (asset_path is null or asset_path like id::text || '/_%'),
  constraint filters_thumbnail_path_prefix
    check (thumbnail_path is null or thumbnail_path like id::text || '/_%'),
  constraint filters_preview_path_prefix
    check (preview_path is null or preview_path like id::text || '/_%'),
  -- A filter cannot be switched on without its real asset and thumbnail.
  constraint filters_active_requires_assets
    check (not is_active or (asset_path is not null and thumbnail_path is not null))
);

comment on column public.filters.is_active is
  'Availability in the customer app. Defaults to false; can only be true when asset_path and thumbnail_path are set.';

create index filters_category_sort_idx on public.filters (category_id, sort_order);
create index filters_active_category_sort_idx on public.filters (category_id, sort_order) where is_active;

create trigger filters_set_updated_at
  before update on public.filters
  for each row execute function public.set_updated_at();

-- ---------------------------------------------------------------------------
-- Privileges and RLS
-- Customers: read active filters in active categories. Admins: full control.
-- ---------------------------------------------------------------------------
alter table public.filter_categories enable row level security;
alter table public.filters enable row level security;

revoke all on public.filter_categories, public.filters from anon, authenticated;
grant select, insert, update, delete on public.filter_categories, public.filters to authenticated;
grant all on public.filter_categories, public.filters to service_role;

create policy filter_categories_select on public.filter_categories
  for select to authenticated
  using (is_active or (select public.is_admin()));

create policy filter_categories_admin_insert on public.filter_categories
  for insert to authenticated
  with check ((select public.is_admin()));

create policy filter_categories_admin_update on public.filter_categories
  for update to authenticated
  using ((select public.is_admin()))
  with check ((select public.is_admin()));

create policy filter_categories_admin_delete on public.filter_categories
  for delete to authenticated
  using ((select public.is_admin()));

create policy filters_select on public.filters
  for select to authenticated
  using (
    (select public.is_admin())
    or (
      is_active
      and exists (
        select 1 from public.filter_categories c
        where c.id = filters.category_id and c.is_active
      )
    )
  );

create policy filters_admin_insert on public.filters
  for insert to authenticated
  with check ((select public.is_admin()));

create policy filters_admin_update on public.filters
  for update to authenticated
  using ((select public.is_admin()))
  with check ((select public.is_admin()));

create policy filters_admin_delete on public.filters
  for delete to authenticated
  using ((select public.is_admin()));
