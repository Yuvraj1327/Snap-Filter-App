# Snap Filter Admin (React)

Admin panel for the Snap Filter app: dashboard, filters, categories, users, subscriptions,
push notifications and reports. React 19 + Vite + react-router-dom, plain JavaScript.

> **Status (Step 8):** all modules below are implemented against the FastAPI admin API and
> tested (unit, server-rendered components, and an integration suite against the real backend
> and PostgreSQL). It has **not** been connected to a real Supabase project, and no browser
> run has been done by the developer yet; see [Known limits](#known-limits).

## Install and run

```bash
cd admin
npm install
cp .env.example .env      # then fill in the values below
npm run dev               # http://localhost:5173
```

| Command | Purpose |
|---|---|
| `npm run dev` | Dev server with hot reload (http://localhost:5173) |
| `npm run build` | Production build into `dist/` (static files, serve from any static host) |
| `npm run preview` | Serve the production build locally |
| `npm run lint` | oxlint |
| `npm test` | Unit tests + server-rendered component tests (no backend needed) |
| `npm run test:integration` | Real-API tests: starts a throwaway PostgreSQL + the real FastAPI backend (needs `brew install postgresql@16` and `backend/.venv`) |

## Environment variables

Vite exposes only `VITE_*` variables, and everything in them is **bundled into the browser and
is public**. Only the Supabase **anon** key belongs here. The service-role key must never be
added to the admin panel. All configuration is read in one place, `src/config/env.js`.

| Variable | Meaning |
|---|---|
| `VITE_APP_ENV` | `dev` / `staging` / `prod` (display only) |
| `VITE_API_BASE_URL` | FastAPI origin, e.g. `http://localhost:8000` (no trailing slash, **no** `/api/v1`) |
| `VITE_SUPABASE_URL` | Supabase project URL (used only for sign-in / refresh / sign-out) |
| `VITE_SUPABASE_ANON_KEY` | Supabase anon (public) key |

The backend must list the admin's origin in `CORS_ORIGINS` (default `http://localhost:5173`).
Missing variables are reported on the login page, and sign-in is disabled until they are set.

## Authentication flow

1. The login page signs in with **Supabase Auth** (REST, anon key) using email + password. No
   Supabase library is needed; see `src/services/supabaseAuth.js`.
2. Immediately after sign-in, and again on every page reload, the panel calls
   **`GET /api/v1/auth/permissions`** on FastAPI. Only `is_admin && is_active` gets in. A
   customer (or disabled) account is signed out at once and sees "This account does not have
   administrator access." The panel's own check is for display only: **every `/admin/*` request is
   authorised again by the backend** (`require_admin`, role read from the database each time).
3. Every API call carries `Authorization: Bearer <access token>`. The token is refreshed shortly
   before it expires. A `401` triggers exactly one refresh and retry; if that fails the session
   ends with "Your session has expired. Please sign in again."
4. A `403 admin_required` mid-session (rights revoked) signs the user out. Other `403`s (for example
   "you cannot change your own role") are shown as ordinary errors.
5. The session (access + refresh token issued for the anon key) is kept in `localStorage` so a
   reload stays signed in; logout clears it and revokes the Supabase session.

### Admin role requirement

An account is an admin when `profiles.role = 'admin'` and `profiles.is_active = true`. There is no
self-service way to become an admin. Promote an existing user from **Users → Details → Make
admin** (done by another admin) or with SQL in the first-setup case:

```sql
update public.profiles set role = 'admin' where id = (select id from auth.users where email = 'you@example.com');
```

## Modules

| Module | What it does | Backend |
|---|---|---|
| **Dashboard** | Users, filters (total/active/inactive), subscribers by plan, usage and download notes. Real figures only. | `GET /admin/dashboard` |
| **Filter Management** | Search, filter by category/status, paginate; add, edit, move category, replace thumbnail/asset/preview, enable/disable, delete (with confirmation; stored files are deleted too). | `/admin/filters` |
| **Categories** | List, add, edit, enable/disable, view a category's filters, delete (blocked with an explanation while it still has filters). | `/admin/categories` |
| **Users** | Search, role/status filters, details (registration, referrals, devices, current subscription), disable/enable and role change (never on your own account). No passwords or secrets are shown. | `/admin/users` |
| **Subscriptions** | *Plans*: add, edit, enable/disable, price, duration, store product IDs. *Subscribers*: filter by status/plan/user, details, per-user history, manual grant, cancel. | `/admin/subscription-plans`, `/admin/subscriptions` |
| **Notifications** | Save a draft, send to all active users or specific user IDs, history with delivery counts. | `/admin/notifications` |
| **Reports** | Registered users, app usage, filter usage, downloads, with date range (UTC), event/platform filters, charts and tables. | `/admin/reports/*` |
| **Settings** | Read-only account info and sign out. | `/auth/permissions` |

### Rules the panel enforces

- **Data is real.** Nothing is invented. Missing values show "—", not 0. While data loads you see
  skeletons, and an unreachable API shows an error with a retry button.
- **Purchases cannot be marked verified.** Store purchases are verified only by the customer
  endpoint against Google Play / App Store. Admins can *grant manual subscriptions* (always labelled
  "Manual grant", never shown as paid) and *cancel* subscriptions. The backend also refuses to extend
  or reactivate a store purchase (`store_subscription_locked`).
- **Notifications are never reported as delivered.** The history shows *Accepted by provider*
  (what the push provider returned), *Failed*, and *Read in app* (confirmed by the app itself).
  If no push provider is configured the send is refused with a clear message and nothing changes.
- **Filters are created inactive** and can only be enabled once an asset and thumbnail exist.

## Uploads (filters)

Uploading never sends files through the panel's own server and never uses a Supabase secret:
the panel asks FastAPI for a one-time signed upload URL (`POST /admin/filters/{id}/uploads`),
`PUT`s the file to it as `multipart/form-data` (field `file`), then saves the returned path on the
filter. The backend removes the replaced object once the new path is saved.

## Project layout

| Path | Purpose |
|---|---|
| `src/config/env.js` | The only reader of `import.meta.env` |
| `src/services/` | `apiClient.js` (token, 401/403 policy, error envelope), `supabaseAuth.js`, `authController.js` (auth state machine), one `*Service.js` per module |
| `src/context/` | React bindings for the auth controller |
| `src/hooks/` | `useResource` (loading/error/reload), `useAction` (mutation + toasts) |
| `src/components/ui/` | Reusable UI: Card, DataTable, Pagination, Modal/ConfirmDialog, Toast, Skeleton, states, form fields, charts, date range |
| `src/layouts/`, `src/pages/`, `src/routes/` | Shell (sidebar, top bar, profile menu), pages, route table |
| `src/styles/theme.css`, `app.css` | All colours/sizes in one theme file; responsive rules |
| `src/utils/` | Formatting, validation (mirrors backend limits), date ranges, chart maths, error types |

**Layering rule:** components never call `fetch`. They use hooks, which call `services/`, which use
`services/apiClient.js`.

## Production build and configuration

```bash
VITE_API_BASE_URL=https://api.example.com \
VITE_SUPABASE_URL=https://<ref>.supabase.co \
VITE_SUPABASE_ANON_KEY=<anon key> \
npm run build           # static output in dist/
```

Serve `dist/` from any static host with a fallback to `index.html` for client-side routes, and add
the host's origin to the backend's `CORS_ORIGINS`. (Deployment itself is not part of this step.)

## Testing

- `npm test`: 56 tests: API client (token, 401 refresh, 403, errors), auth controller (login,
  invalid credentials, customer rejection, persistence, expiry, logout), utilities, and server-rendered
  components (guard, login notices, navigation, loading/empty/error states, responsive CSS).
- `npm run test:integration`: 25 tests of the **real services and auth controller against the real
  FastAPI backend and PostgreSQL** (every module, uploads, validation, 403/401/409/503 paths, reports
  from real usage events). Supabase Auth and Storage are local stand-ins (`test/integration/`), not Supabase.

## Known limits

- **AR asset format is undefined.** No AR SDK has been selected (see `docs/AR_SDK_EVALUATION.md`), so
  the panel stores an AR asset exactly as uploaded and does not validate or interpret it. Compatibility
  has to be verified once the SDK is chosen. No filter assets exist yet (0 of 150 integrated).
- **Not run against real services:** a real Supabase project (Auth + Storage CORS and the signed-upload
  `PUT` contract), a real FCM push provider and real store purchases.
- **No browser run:** layouts are verified from markup and CSS rules, not by looking at them in a browser
  or on devices.
- **Downloads** are only first-open events recorded by the app. Store download counts live in Play
  Console / App Store Connect and are not available here.
- Password / email changes are done through Supabase Auth, not in this panel.
