-- Rollback of 20261220100000_filter_placement. DESTRUCTIVE for the new columns only: the alignment metadata
-- and the original_path pointers are dropped. Every pre-existing column and row is untouched.
-- The filter-originals bucket is removed ONLY if it is empty: stored originals are never deleted by a
-- rollback (empty the bucket yourself, deliberately, if you really want them gone).
-- Run on STAGING first; run on production only with a backup.
begin;
drop policy if exists "filter originals: admin upload" on storage.objects;
drop policy if exists "filter originals: admin read" on storage.objects;
delete from storage.buckets
  where id = 'filter-originals'
    and not exists (select 1 from storage.objects where bucket_id = 'filter-originals');
alter table public.filters
  drop constraint if exists filters_asset_meta_is_object,
  drop constraint if exists filters_placement_is_object,
  drop constraint if exists filters_kind_valid,
  drop constraint if exists filters_original_differs_from_asset,
  drop constraint if exists filters_original_path_prefix,
  drop column if exists asset_meta,
  drop column if exists placement,
  drop column if exists kind,
  drop column if exists original_path;
commit;
