-- 20261209100700_storage
-- Private buckets for filter assets and previews, plus storage RLS.
--
--   filter-assets    AR filter asset files          (format intentionally not restricted)
--   filter-previews  thumbnails and preview images  (images only, 2 MiB max)
--
-- Both buckets are PRIVATE (no public URLs). Object keys follow
-- '<filter_id>/<file name>'. Customers can read an object only while its
-- filter and category are active; only admins can upload, replace or delete.
-- Captured user photos are NOT stored in Supabase (they are saved to the
-- device gallery).

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values
  ('filter-assets',   'filter-assets',   false, null,    null),
  ('filter-previews', 'filter-previews', false, 2097152, array['image/png', 'image/jpeg', 'image/webp'])
on conflict (id) do update
  set public             = excluded.public,
      file_size_limit    = excluded.file_size_limit,
      allowed_mime_types = excluded.allowed_mime_types;

create policy "filter files: read active or admin"
  on storage.objects for select to authenticated
  using (
    bucket_id in ('filter-assets', 'filter-previews')
    and (
      (select public.is_admin())
      or exists (
        select 1
        from public.filters f
        join public.filter_categories c on c.id = f.category_id
        where f.is_active
          and c.is_active
          and f.id::text = split_part(objects.name, '/', 1)
      )
    )
  );

create policy "filter files: admin upload"
  on storage.objects for insert to authenticated
  with check (
    bucket_id in ('filter-assets', 'filter-previews')
    and (select public.is_admin())
  );

create policy "filter files: admin update"
  on storage.objects for update to authenticated
  using (
    bucket_id in ('filter-assets', 'filter-previews')
    and (select public.is_admin())
  )
  with check (
    bucket_id in ('filter-assets', 'filter-previews')
    and (select public.is_admin())
  );

create policy "filter files: admin delete"
  on storage.objects for delete to authenticated
  using (
    bucket_id in ('filter-assets', 'filter-previews')
    and (select public.is_admin())
  );
