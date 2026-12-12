# Local config for a plain `flutter run`

The app's settings (`API_BASE_URL`, `SUPABASE_URL`, ...) are read at build time. Normally they are passed with
`--dart-define-from-file=.env`. For **local development**, this folder lets a plain `flutter run` (and the IDE's
Run button) work without that flag:

```bash
# once, from the mobile/ folder (after copying .env.example to .env and filling it in)
ln -s ../../.env assets/env/app.env
```

- `app.env` is git-ignored: it is only a link to your own `.env`, never committed.
- A `--dart-define` always wins; the file only fills in settings that were not defined.
- **Release builds never read it.** Build releases with `--dart-define-from-file=.env` (or CI secrets).
- Put only public client values in `.env` (the Supabase **anon/publishable** key, URLs, Firebase client ids, AdMob ids).
  Never the Supabase service-role key.
- Without the link (fresh clone, CI) this folder just holds this README and nothing breaks.
