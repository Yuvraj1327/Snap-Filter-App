-- Custom offline 3D AR filters: a GLB hairstyle/beard model stored in Supabase Storage and rendered ON THE DEVICE (MediaPipe + Filament).
--
--   provider = 'custom_3d'   the GLB lives in the private `filter-assets` bucket (asset_path); the app downloads it once, verifies
--                            model_sha256, caches it and renders it locally. No Snapchat Lens, no Lens ids, no cloud face processing.
--
-- model_meta is MEASURED by the backend from the uploaded file (backend/app/services/model_3d.py): validity, size, triangles, textures
-- and the automatically derived fitting profile. Nobody types alignment values in. A custom_3d filter can only be live when that
-- analysis says status = 'ok'.
--
-- Additive: existing rows are untouched. `model_3d` (a 3D model published as a Camera Kit Lens) keeps its meaning.

alter table public.filters
  add column if not exists model_meta   jsonb,
  add column if not exists model_sha256 text,
  add column if not exists model_bytes  bigint;

alter table public.filters drop constraint if exists filters_provider_valid;
alter table public.filters add constraint filters_provider_valid
  check (provider in ('overlay_2d', 'snap_lens', 'model_3d', 'custom_3d'));

-- The Lens rule now applies to the two Camera Kit providers only.
alter table public.filters drop constraint if exists filters_live_lens_needs_ids;
alter table public.filters add constraint filters_live_lens_needs_ids
  check (provider not in ('snap_lens', 'model_3d') or not is_active or lens_id is not null);

alter table public.filters add constraint filters_custom3d_has_no_lens
  check (provider <> 'custom_3d' or lens_id is null);

alter table public.filters add constraint filters_model_sha256_format
  check (model_sha256 is null or model_sha256 ~ '^[0-9a-f]{64}$');

alter table public.filters add constraint filters_model_bytes_positive
  check (model_bytes is null or model_bytes > 0);

-- Customers never see a 3D filter whose model was not validated: it needs its GLB, thumbnail, hash and an 'ok' analysis.
alter table public.filters add constraint filters_custom3d_live_ready
  check (
    provider <> 'custom_3d' or not is_active
    or (asset_path is not null and thumbnail_path is not null and model_sha256 is not null
        and model_meta is not null and model_meta ->> 'status' = 'ok')
  );

comment on column public.filters.model_meta is 'custom_3d: backend analysis of the GLB (status, kind, problems, warnings, stats, fit)';
comment on column public.filters.model_sha256 is 'custom_3d: SHA-256 of the stored GLB; the app verifies its download against it';
comment on column public.filters.model_bytes is 'custom_3d: size of the stored GLB in bytes';
