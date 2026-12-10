# Coding Conventions

## Naming

| Area | Files / folders | Types | Functions / variables |
|---|---|---|---|
| Flutter (Dart) | `snake_case.dart` | `PascalCase` | `camelCase`; constants `camelCase` |
| FastAPI (Python) | `snake_case.py` | `PascalCase` | `snake_case`; constants `UPPER_SNAKE` |
| React (JS) | components `PascalCase.jsx`; others `camelCase.js` | components `PascalCase` | `camelCase`; hooks `useThing` |
| REST | lowercase plural nouns, kebab-case: `/api/v1/filter-categories` | | JSON fields `snake_case` |

## General rules

- No secrets in code; configuration only through the centralised config module
  of each component (`app_config.dart`, `settings.py`, `env.js`).
- Never use the Supabase service-role key outside `backend/`.
- One responsibility per module; keep frontend and backend separate.
- Add a dependency only when the current step needs it, and say why.
- Handle errors through the shared error types; never swallow exceptions.
- Do not log tokens, keys or personal data.
- Tests live next to the stack's convention (`mobile/test`, `backend/tests`,
  `admin/src/**/*.test.js`) and must pass before a step is called complete.

## Database migrations

- One timestamped, forward-only file per change in `supabase/migrations/`; never edit an applied one.
- New tables enable RLS in the same migration and grant only the privileges needed (no
  privileges for `anon`). Writes by customers need an explicit policy and a test.
- Add or update tests in `supabase/tests/rls_tests.sql`; `run_local.sh` must pass.
- Never apply a migration to a live project without a `--dry-run` review and approval.

## Tooling

- Flutter: `flutter analyze`, `flutter test` (rules: `flutter_lints`).
- Backend: `pytest`.
- Database: `./supabase/tests/run_local.sh`.
- Admin: `npm run lint` (oxlint), `npm test`, `npm run build`.
