-- Undo 20261222100000_custom_3d_models.sql. custom_3d rows are KEPT as inactive 'model_3d' drafts (their GLB and thumbnail are not
-- deleted); only the model_* columns, which would be lost, are dropped. Nothing else changes.
begin;
update public.filters set is_active = false, provider = 'model_3d' where provider = 'custom_3d';
alter table public.filters
  drop constraint if exists filters_custom3d_live_ready,
  drop constraint if exists filters_model_bytes_positive,
  drop constraint if exists filters_model_sha256_format,
  drop constraint if exists filters_custom3d_has_no_lens,
  drop constraint if exists filters_live_lens_needs_ids,
  drop constraint if exists filters_provider_valid,
  drop column if exists model_bytes,
  drop column if exists model_sha256,
  drop column if exists model_meta;
alter table public.filters add constraint filters_provider_valid check (provider in ('overlay_2d', 'snap_lens', 'model_3d'));
alter table public.filters add constraint filters_live_lens_needs_ids check (provider = 'overlay_2d' or not is_active or lens_id is not null);
commit;
