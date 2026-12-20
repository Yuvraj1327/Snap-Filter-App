-- Undo 20261221100000_filter_provider.sql. Lens-backed filters (provider <> 'overlay_2d') lose their Lens ids, so they are
-- switched off first: after the rollback they would otherwise be live 2D filters without a picture.
begin;
update public.filters set is_active = false where provider <> 'overlay_2d';
alter table public.filters drop constraint if exists filters_active_requires_assets;
alter table public.filters
  drop constraint if exists filters_live_lens_needs_ids,
  drop constraint if exists filters_overlay_has_no_lens,
  drop constraint if exists filters_lens_ids_length,
  drop constraint if exists filters_lens_ids_together,
  drop constraint if exists filters_provider_valid,
  drop column if exists lens_group_id,
  drop column if exists lens_id,
  drop column if exists provider;
alter table public.filters add constraint filters_active_requires_assets
  check (not is_active or (asset_path is not null and thumbnail_path is not null));
commit;
