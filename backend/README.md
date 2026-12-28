# Backend (FastAPI)

REST API between the Flutter app / React admin panel and Supabase. See the
[root README](../README.md), [architecture doc](../docs/ARCHITECTURE.md) and
[database doc](../docs/DATABASE.md).
 

 h
## Setup

```bash
cd backend
python3.11 -m venv .venv && source .venv/bin/activate
pip install -r requirements-dev.txt     # runtime deps + pytest
cp .env.example .env                    # fill in real values (never commit .env)
```

### Environment variables

All configuration is read from the environment (or `.env`) in `app/config/settings.py`.

| Variable | Required | Purpose |
|---|---|---|
| `APP_ENV` | no (`dev`) | `dev` / `staging` / `prod`. `prod` disables `/docs`, `/redoc`, `/openapi.json` |
| `CORS_ORIGINS` | no | Comma-separated browser origins (admin panel, website) |
| `SUPABASE_URL` | yes | Project URL; also derives JWT issuer and JWKS URL |
| `SUPABASE_ANON_KEY` | for account deletion | Used only to re-check a customer's password against Supabase Auth before an account is deleted (without it, `POST /users/me/account-deletion` returns 503) |
| `SUPABASE_SERVICE_ROLE_KEY` | for storage and account deletion | **Server-only.** Signs download URLs, issues upload URLs, deletes the auth user on account deletion |
| `SUPABASE_DB_URL` | yes | **Server-only.** Postgres connection string (Dashboard -> Connect) |
| `SUPABASE_JWT_SECRET` | HS256 projects | Verifies access tokens. Leave empty for asymmetric keys (JWKS is used) |
| `SUPABASE_JWT_ISSUER` / `SUPABASE_JWT_AUDIENCE` | no | Default `{SUPABASE_URL}/auth/v1` / `authenticated` |
| `DB_POOL_MIN_SIZE`, `DB_POOL_MAX_SIZE`, `DB_POOL_TIMEOUT_SECONDS` | no | Connection pool tuning |
| `SUPABASE_BUCKET_FILTER_ASSETS`, `SUPABASE_BUCKET_FILTER_PREVIEWS`, `SUPABASE_BUCKET_PROFILE_PHOTOS` | no | Private bucket names |
| `SIGNED_URL_TTL_SECONDS` | no (3600) | Signed URL lifetime, 60..86400 |
| `PUSH_PROVIDER` | no (`none`) | `none` or `fcm` (Firebase Cloud Messaging); see "Push, purchases" below |
| `FCM_SERVICE_ACCOUNT_FILE` / `FCM_SERVICE_ACCOUNT_JSON`, `FCM_PROJECT_ID` | for `fcm` | Firebase service account (**server-only**) |
| `GOOGLE_PLAY_PACKAGE_NAME`, `GOOGLE_PLAY_SERVICE_ACCOUNT_FILE` / `_JSON` | for Android purchases | Play Console API service account (**server-only**) |
| `APPLE_BUNDLE_ID`, `APPLE_ISSUER_ID`, `APPLE_KEY_ID`, `APPLE_PRIVATE_KEY_FILE` / `APPLE_PRIVATE_KEY`, `APPLE_ALLOW_SANDBOX` | for iOS purchases | App Store Server API key (**server-only**) |

The service-role key and DB URL must never reach Flutter or React.

## Run

```bash
uvicorn app.main:app --reload --port 8000
```

- Swagger UI: <http://localhost:8000/docs> (ReDoc at `/redoc`, schema at `/openapi.json`), non-prod only
- Liveness: `GET /health`. Readiness (checks the database): `GET /health/ready`
- Versioned API root: `/api/v1`

The app starts without Supabase configured: `/health` works, and anything needing the
database or storage returns a clear 503 (`database_not_configured`, `storage_not_configured`).

## Authentication and authorization

1. The client signs up / logs in / refreshes **directly against Supabase Auth** and receives an access token.
2. The client sends `Authorization: Bearer <access_token>` to this API.
3. The API verifies the token (signature, `exp`, `iss`, `aud`, `role=authenticated`, UUID `sub`). HS256 uses
   `SUPABASE_JWT_SECRET`; ES256/RS256 use the project's JWKS. Invalid -> `401`; expired -> `401 token_expired`.
4. The user's `role` and `is_active` are loaded from `public.profiles` on **every** request, never from token claims.
   Missing profile or disabled account -> `403`.
5. Everything under `/api/v1/admin` requires role `admin` (router-level dependency; a test walks every admin route).
   Customers get `403 admin_required`.

The backend connects to Postgres directly, which bypasses RLS, so these checks are the access control.

All errors share one envelope: `{"error": {"code", "message", "details"}}`.

## Endpoints (`/api/v1`)

| Area | Endpoints |
|---|---|
| Auth | `GET /auth/verify`, `GET /auth/permissions` |
| Users | `GET /users/me`, `GET`/`PATCH /users/me/profile`, `GET`/`PUT /users/me/language`; customer settings: `PATCH /users/me/profile` also takes `phone_number` / `date_of_birth`, `POST /users/me/photo/upload-url`, `PATCH`/`DELETE /users/me/photo`, `GET`/`PATCH /users/me/preferences`, `POST /users/me/account-deletion` (password + `confirm: true`; 403 on a wrong password, 409 for admins) |
| Categories | `GET /categories`, `/categories/{id}`, `/categories/{id}/filters` |
| Filters | `GET /filters` (pagination, category, sort), `/filters/search`, `/filters/{id}`, `/filters/{id}/preview`, `/filters/{id}/asset` |
| Subscriptions | `GET /subscription-plans`, `/subscriptions/me`, `/subscriptions/me/status`, `/subscriptions/me/{id}`; `POST /subscriptions/verify-purchase` (store-verified; 501 until credentials are set) |
| Referrals | `GET /referrals/me`, `/referrals/me/history`; `POST /referrals/validate`, `/referrals/apply` |
| Notifications | `GET /notifications`, `POST /notifications/{id}/read`; devices: `POST /devices`, `PUT`/`DELETE /devices/{id}` |
| Usage | `POST /usage/events` |
| App config (public) | `GET /app/config`: no sign-in; maintenance mode, version policy, links, active languages. Only customer-facing fields |
| Feedback | `POST /feedback` (10 per user per hour, then `429 feedback_rate_limited`) |
| Featured (customer) | `GET /filters/featured` |
| Admin: catalog | CRUD + `enable`/`disable` for `/admin/categories` and `/admin/filters`; `POST /admin/filters/{id}/uploads` (signed upload URLs) |
| Admin: users | `GET /admin/users`, `GET`/`PATCH /admin/users/{id}` |
| Admin: subscriptions | `/admin/subscription-plans` (CRUD without delete, enable/disable), `/admin/subscriptions` (list, manual grant, get, patch; a store purchase can only be cancelled, never extended or reactivated: `store_subscription_locked`) |
| Admin: notifications | `POST`/`GET /admin/notifications`, `GET /admin/notifications/{id}`, `POST /admin/notifications/{id}/send` |
| Admin: reports | `GET /admin/dashboard`, `/admin/dashboard/insights`, `/admin/reports/usage`, `/filters`, `/users`, `/downloads`, `/filter-analytics`, `/trending` |
| Admin: app configuration | `GET`/`PATCH /admin/app-settings`, `POST /admin/app-settings/logo-upload`; languages: `GET`/`POST /admin/languages`, `PATCH`/`DELETE /admin/languages/{code}`, `POST /admin/languages/{code}/default` |
| Admin: featured | `GET /admin/featured-filters`, `PUT`/`DELETE /admin/featured-filters/{filter_id}`; `GET /admin/filters` also takes `is_featured` and `missing_files` |
| Admin: feedback | `GET /admin/feedback`, `/summary`, `GET`/`PATCH`/`DELETE /admin/feedback/{id}` |
| Admin: referrals | `GET /admin/referrals`, `/summary`; `DELETE /admin/referrals/{id}` (revoke) |
| Admin: my account | `GET`/`PATCH /admin/me/profile`, `POST /admin/me/avatar-upload`, `GET`/`PUT /admin/me/preferences` |
| Health | `GET /health`, `GET /health/ready` (outside `/api/v1`) |

Full request/response schemas are in Swagger.

### Storage

Buckets are private, objects live at `<filter_id>/<file>`. Customers receive short-lived signed
download URLs (only for active filters); admins upload by requesting signed upload URLs
(`POST /admin/filters/{id}/uploads`) and PUT the bytes straight to Supabase Storage. File bytes never
pass through the API.

### Push and purchases (provider code is written and unit-tested against mocked HTTP; no real credentials have been used)

- **Push (`PUSH_PROVIDER=fcm`):** admin "send" delivers through FCM HTTP v1 and records each result
  (`sent` / `failed`). Tokens FCM reports as invalid are removed from `user_devices`. With no provider or
  no credentials, send returns `503 push_provider_not_configured` and records no deliveries.
- **Purchase verification:** `POST /subscriptions/verify-purchase` asks the store itself (Google Play
  `subscriptionsv2`, App Store Server API) and trusts only the store's reply: product, bundle/package,
  expiry and state come from the store, never from the client. A purchase tied to another account is
  refused (`purchase_already_claimed`). A store without credentials answers
  `501 purchase_verification_not_configured` and creates nothing. Admin grants stay `source="manual"`.
- **Not done:** no store server-to-server notifications (Google RTDN / App Store Server Notifications), so
  renewals and cancellations are picked up when the app next verifies or restores a purchase, and a
  subscription is valid only until the expiry the store last reported.
- **Download statistics:** `GET /admin/reports/downloads` returns `data_available: false` until the app reports
  `first_open` usage events.

## Tests

```bash
pytest                                   # 247 tests
ruff check .                             # lint (backend/ruff.toml)
python scripts/smoke_production.py       # boots real uvicorn with APP_ENV=prod against a throwaway DB
python scripts/check_client_contracts.py # every Flutter/admin API call exists in the OpenAPI schema
pip-audit -r requirements.txt            # dependency vulnerabilities (needs network)
```

With `APP_ENV=prod` the app refuses to start on an unsafe configuration (non-https Supabase URL, missing
DB URL/service key, empty or localhost/`*`/non-https CORS origins, `DEBUG` on). httpx/httpcore logging is
capped at WARNING because Google Play purchase tokens appear in request URLs. Deployment: see
[`../docs/DEPLOYMENT.md`](../docs/DEPLOYMENT.md). There is **no rate limiting** yet; put the API behind a
gateway that provides it.

The suite runs against a **real throwaway PostgreSQL** with every migration in `supabase/migrations` applied
to a Supabase shim, so the real schema, constraints and enums are exercised. Storage and push are fakes; JWTs
are minted with a test secret (plus an ES256/JWKS case). No Supabase account or network is needed. It needs
the PostgreSQL 16 binaries (`brew install postgresql@16`); DB tests are skipped if they are absent.

## Layout (`app/`)

| Folder | Purpose |
|---|---|
| `main.py` | App factory `create_app(...)`: pool lifespan, CORS, error handlers, routers |
| `config/` | `Settings`, the only reader of env vars |
| `core/` | Exceptions, error handlers, token verification |
| `api/` | `deps.py` (auth, DB, service wiring), `health.py`, `v1/router.py`, `v1/endpoints/` (+ `admin/`) |
| `schemas/` | Pydantic request/response models |
| `models/` | `CurrentUser` |
| `services/` | Business rules; no HTTP, no SQL |
| `repositories/` | SQL only |
| `integrations/` | Adapters: storage, push, purchase verification |
| `database/` | Connection pool |
| `utils/` | Pagination |

Request flow: `endpoint -> service -> repository -> Postgres`.
