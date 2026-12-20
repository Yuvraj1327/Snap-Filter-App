-- 20261220100000_filter_placement
-- Automatic alignment metadata and original-picture preservation for 2D filters.
-- ADDITIVE ONLY: no existing column, row, file or policy is changed. Verify on STAGING first
-- (docs/FILTER_AUTOPLACEMENT.md, "Staging migration procedure"); rollback:
-- supabase/rollback/20261220100000_filter_placement_down.sql
--
-- The admin only uploads a picture. The backend keeps that upload untouched and stores what it derived:
--   original_path  the uploaded PNG/WebP exactly as received, in its own private bucket `filter-originals`
--                  (admin-only; customers can never read it). Written once, never replaced; reprocessing
--                  reads it and writes NEW optimised files. Null = no original kept (every filter that
--                  existed before this migration).
--   kind           'hair' | 'beard' as detected (or corrected by the admin); null = not analysed
--   placement      alignment metadata, schema v2; null = the app uses its built-in layout
--   asset_meta     how the picture was processed, warnings, the placement for the other kind
-- Nothing here is edited by hand. asset_path stays the OPTIMISED picture the app downloads.

alter table public.filters
  add column original_path text,
  add column kind          text,
  add column placement     jsonb,
  add column asset_meta    jsonb,
  add constraint filters_original_path_prefix
    check (original_path is null or original_path like id::text || '/_%'),
  add constraint filters_original_differs_from_asset
    check (original_path is null or original_path is distinct from asset_path),
  add constraint filters_kind_valid check (kind is null or kind in ('hair', 'beard')),
  add constraint filters_placement_is_object check (placement is null or jsonb_typeof(placement) = 'object'),
  add constraint filters_asset_meta_is_object check (asset_meta is null or jsonb_typeof(asset_meta) = 'object');

comment on column public.filters.original_path is
  'Uploaded picture, untouched (bucket filter-originals). Immutable: reprocessing never overwrites it.';
comment on column public.filters.placement is
  'Automatically generated face-alignment metadata (schema v2). Null for filters without it.';

-- ---------------------------------------------------------------------------
-- Bucket for the untouched uploads. Private, PNG/WebP only, 8 MiB max (the backend's upload limit).
-- Object keys follow '<filter_id>/original-<random>.<png|webp>'.
-- Admins may read and add objects directly; there is deliberately NO update or delete policy, so a
-- client can never overwrite or remove an original. Only the backend (service role, which bypasses RLS)
-- deletes one, and only when the filter itself is deleted. Customers have no policy at all.
-- ---------------------------------------------------------------------------
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('filter-originals', 'filter-originals', false, 8388608, array['image/png', 'image/webp'])
on conflict (id) do nothing;

create policy "filter originals: admin read"
  on storage.objects for select to authenticated
  using (bucket_id = 'filter-originals' and (select public.is_admin()));

create policy "filter originals: admin upload"
  on storage.objects for insert to authenticated
  with check (bucket_id = 'filter-originals' and (select public.is_admin()));
