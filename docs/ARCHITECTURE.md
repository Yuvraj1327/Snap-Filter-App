# Architecture

## Components and responsibilities

| Component | Tech | Responsibility |
|---|---|---|
| `mobile/` | Flutter (Dart) | Customer app: camera, AR filters, auth UI, profile, settings, subscriptions, referrals, notifications, ads. Presentation and device features only — no business rules that must be trusted. |
| `admin/` | React.js (Vite) | Admin panel: dashboard, filter/category/user/subscription/notification management, reports. |
| `backend/` | FastAPI (Python) | The trusted API layer. Verifies identity, enforces authorization, validates input, applies business rules, and is the only component that talks to Supabase with privileged credentials. |
| Supabase | PostgreSQL, Auth, Storage | Data store, identity provider (Supabase Auth), file storage, Row Level Security. |
| `website/` | Astro (static) | Public information site: static content, configurable store links and contact details. No backend calls. |

## Communication

```
┌────────────┐   Supabase Auth (sign-up/login)   ┌────────────────┐
│ Flutter app│──────────────────────────────────▶│                │
└─────┬──────┘                                   │    Supabase    │
      │ HTTPS + Bearer JWT                       │  Auth · DB ·   │
      ▼                                          │  Storage · RLS │
┌────────────┐   service-role / user JWT         │                │
│  FastAPI   │──────────────────────────────────▶│                │
└─────▲──────┘                                   └────────────────┘
      │ HTTPS + Bearer JWT                               ▲
┌─────┴──────┐   Supabase Auth (admin login)             │
│ React admin│───────────────────────────────────────────┘
└────────────┘
```

1. **Authentication.** Flutter and React sign users in directly with Supabase Auth
   (anon key). Supabase returns a JWT access token.
2. **API calls.** Every data request goes to FastAPI under `/api/v1` with
   `Authorization: Bearer <access token>`. Clients do **not** query Supabase
   tables directly.
3. **Verification.** FastAPI verifies the JWT on each request, then
   authorizes: a normal user can access their own data; admin endpoints require
   an admin role. The role lives in `profiles.role` and is read from the database on every
   request, never from token claims.
4. **Data access.** FastAPI reads/writes Postgres directly (`SUPABASE_DB_URL`) through repositories,
   which bypasses RLS, so authorization is enforced in code and covered by tests. RLS stays
   enabled as defence in depth, so a leaked anon key cannot read or write
   protected tables.
5. **Files.** Filter assets and previews live in two **private** Supabase Storage buckets
   (no public URLs). Uploads and privileged storage operations go through FastAPI, which
   also issues short-lived signed URLs to the apps. Schema, RLS and storage policies are
   documented in [DATABASE.md](DATABASE.md).

### Secrets and key placement

| Secret | Backend | Flutter | React admin |
|---|---|---|---|
| Supabase URL | yes | yes | yes |
| Supabase **anon** key | yes | yes | yes |
| Supabase **service-role** key | **yes (only here)** | **never** | **never** |
| Supabase JWT secret | yes | never | never |
| Push / store-verification credentials | yes | never | never |

Anything in Flutter or React builds is public. Configuration is injected through
environment variables and never hardcoded:

- backend: `.env` → `app/config/settings.py`
- mobile: `--dart-define-from-file=.env` → `lib/config/app_config.dart`
- admin: `VITE_*` in `.env` → `src/config/env.js`

## API conventions

- **Versioning:** all routes live under `/api/v1`. Breaking changes add
  `app/api/v2/` alongside; v1 keeps working. `/health` is unversioned.
- **Structured I/O:** Pydantic schemas for every request and response.
- **Error envelope** — every non-2xx response, from every layer, has this shape:

  ```json
  { "error": { "code": "not_found", "message": "Filter not found.", "details": null } }
  ```

  | HTTP | `code` |
  |---|---|
  | 400 | `bad_request` |
  | 401 | `unauthorized` |
  | 403 | `forbidden` |
  | 404 | `not_found` |
  | 409 | `conflict` |
  | 422 | `validation_error` (`details` = field errors) |
  | 500 | `internal_error` (no internals leaked) |

  `code` is stable and machine-readable; `message` is human-readable.
- **Client side:** Flutter maps it to `AppException`
  (`mobile/lib/core/errors/app_exception.dart`) and React to `ApiError`
  (`admin/src/utils/errors.js`). Network failures use `network_error`.
- **CORS:** only origins in `CORS_ORIGINS` (React admin, later the website).
  The mobile app is not subject to CORS.

## Layering rules

- **Backend:** `endpoint → service → repository → Supabase`. Endpoints handle
  HTTP only; services hold business rules; repositories hold data access.
- **Flutter:** `presentation → repository → service → API`. Feature-specific code
  stays in `features/<name>/`; cross-feature code goes in the top-level
  `services/`, `models/`, `repositories/`, `shared/`.
- **React:** `page/component → hook → service → apiClient`. Components never call
  `fetch` directly.

## Intentionally deferred

- **AR engine / SDK, filter asset format, source of the 150 filters:** not
  chosen (see `docs/AR_SDK_EVALUATION.md`). The camera and face-tracking foundation exists
  behind the `ArEngine` interface (`mobile/lib/features/camera/`); the shipped engine is a
  placeholder that renders nothing. Pending a licence/approval decision from the client.
  The SDK-independent filter pipeline is built (`mobile/lib/features/filters/`: catalog
  repository, versioned asset cache, browser UI; capture and gallery in `features/gallery/`).
  Status of the 150 filters: `docs/FILTER_INTEGRATION_STATUS.md` (0 integrated).
- **Website framework:** Astro 6 (approved in Step 9); static output, configuration via `PUBLIC_*` env vars.
- **Store server notifications** (Google RTDN, App Store Server Notifications): not built. Purchases are
  verified on demand by the backend asking the store; renewals/cancellations are seen on the next
  verify/restore.
- **Push and purchase verification** (Step 7) are implemented (FCM HTTP v1; Google Play and App Store Server
  APIs, all verified on the server, never trusted from the app) but have only been exercised against mocked
  HTTP. Without credentials the backend returns 503/501 rather than faking them (see `backend/README.md`).
