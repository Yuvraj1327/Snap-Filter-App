-- Unified filter catalogue: which engine runs a filter, and (for Snapchat Lenses) which Lens and Lens Group.
--
--   provider = 'overlay_2d'  the existing 2D picture filter (asset_path + placement). Every existing row.
--   provider = 'snap_lens'   a Snapchat Camera Kit Lens from a Lens Group (lens_id + lens_group_id).
--   provider = 'model_3d'    an original 3D hairstyle/beard published as a Camera Kit Lens (same ids). A 3D model that is
--                            not yet a published Lens stays a draft (is_active = false) and is never shown to customers.
--
-- Additive: existing rows get provider 'overlay_2d' and null Lens ids, nothing else changes.

alter table public.filters
  add column if not exists provider text not null default 'overlay_2d',
  add column if not exists lens_id text,
  add column if not exists lens_group_id text;

alter table public.filters
  add constraint filters_provider_valid check (provider in ('overlay_2d', 'snap_lens', 'model_3d')),
  add constraint filters_lens_ids_together check ((lens_id is null) = (lens_group_id is null)),
  add constraint filters_lens_ids_length check (char_length(lens_id) between 1 and 100 and char_length(lens_group_id) between 1 and 100
                                                or lens_id is null),
  add constraint filters_overlay_has_no_lens check (provider <> 'overlay_2d' or lens_id is null),
  -- A Lens-backed filter can only be live when its Lens is known: customers never see an unusable one.
  add constraint filters_live_lens_needs_ids check (provider = 'overlay_2d' or not is_active or lens_id is not null);

-- The 2D rule (a live filter needs its picture and thumbnail) now applies to 2D filters only: a Lens has no picture to store.
alter table public.filters drop constraint filters_active_requires_assets;
alter table public.filters add constraint filters_active_requires_assets
  check (not is_active or provider <> 'overlay_2d' or (asset_path is not null and thumbnail_path is not null));

comment on column public.filters.provider is 'overlay_2d | snap_lens | model_3d: decides which engine applies the filter in the app';
comment on column public.filters.lens_id is 'Snap Lens id (Camera Kit) for snap_lens / model_3d filters';
comment on column public.filters.lens_group_id is 'Snap Lens Group id the Lens is loaded from (Camera Kit)';
