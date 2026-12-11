-- 20261211110000_admin_theme_default_light
-- The admin panel now starts in the light theme. Admins who never chose a theme were
-- given 'system' by the previous default, which follows the operating system (often dark).
-- Reset those to 'light'. The previous migration is minutes old, so no one has deliberately
-- chosen 'system' yet; it remains selectable in Settings -> Appearance.
alter table public.admin_preferences alter column theme set default 'light';
update public.admin_preferences set theme = 'light' where theme = 'system';
