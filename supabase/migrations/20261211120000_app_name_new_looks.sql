-- 20261211120000_app_name_new_looks
-- The app is called "New Looks". Use it as the default name in app_settings and rename the
-- row that still holds the placeholder default. A name an admin typed themselves is left alone.
alter table public.app_settings alter column app_name set default 'New Looks';
update public.app_settings set app_name = 'New Looks' where app_name = 'Snap Filter';
