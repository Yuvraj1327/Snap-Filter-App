-- 20261223100000_beard_style
-- Lets the admin panel tell beards from moustaches. Both are `kind = 'beard'` filters (the app renders them the same way); this
-- column records which of the two a filter is.
--
--   beard_style = 'beard' | 'moustache'   chosen by the admin when the model is uploaded (Beards & Moustaches section)
--   beard_style = null                    not chosen: 2D filters keep using their automatically detected `placement.style`
--                                         ('moustache' = moustache, anything else = beard); everything else counts as a beard.
--
-- ADDITIVE ONLY: one nullable column and one check constraint. No existing row, file, policy or filter is changed, so every
-- existing upload workflow keeps working. Rollback: supabase/rollback/20261223100000_beard_style_down.sql
-- Review with --dry-run before applying to a live project (docs/CONVENTIONS.md).

alter table public.filters
  add column if not exists beard_style text;

alter table public.filters
  add constraint filters_beard_style_valid check (beard_style is null or beard_style in ('beard', 'moustache'));

comment on column public.filters.beard_style is
  'beard | moustache. Only meaningful when kind = ''beard''. Null = not chosen (2D filters fall back to placement.style).';
