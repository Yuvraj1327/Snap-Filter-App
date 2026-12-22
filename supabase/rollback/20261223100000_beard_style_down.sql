-- Undo 20261223100000_beard_style.sql. Only the beard/moustache label is lost; every filter row, file and kind stays as it is.
begin;
alter table public.filters
  drop constraint if exists filters_beard_style_valid,
  drop column if exists beard_style;
commit;
