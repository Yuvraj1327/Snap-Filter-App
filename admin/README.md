# New Looks Admin (React)


Admin panel for the New Looks app: dashboard, filters (with files, featured and trending), categories,
users, referrals, subscriptions, push notifications, feedback & support, reports, app configuration
(versions, maintenance, languages) and account settings. React 19 + Vite + react-router-dom, plain JavaScript.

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

## Sidebar and modules

| Group | Module | What it does | Backend |
|---|---|---|---|
| Overview | **Dashboard** | Users, filters, subscribers, usage, plus: needs-attention alerts, most popular and recently added filters, filter views/applies/photos, new registrations, user activity, subscription and referral trends. Real figures only; an empty period shows "no data", never a placeholder. | `/admin/dashboard`, `/admin/dashboard/insights` |
| App Management | **Filter Management** | Search, filter by category/status/**missing files**; add, edit, enable/disable, delete. **Files** button = asset management: per-slot upload, replace, remove (thumbnail, AR asset, preview), with a live count of filters that still lack files. | `/admin/filters` |
| | **Hairstyles** | Real counts (total, published, draft, by type), search and status/type filters; upload a `.glb` (saved as a draft, duplicate names/files refused), realistic preview photo, edit, **Preview** then publish/unpublish, delete (type the name to confirm). See `docs/ADMIN_REVENUE_STYLES.md`. | `/admin/hairstyles` |
| | **Beards & Moustaches** | The same, with separate beard and moustache counts and a category filter. | `/admin/beard-styles` |
| | **Categories** | List, add, edit, enable/disable, view a category's filters, delete (blocked while it has filters). | `/admin/categories` |
| | **Featured Filters** | Feature/unfeature active filters, set their position, see which are hidden because inactive, and promote **trending** filters (ranked by real `filter_applied` events vs the previous window). | `/admin/featured-filters`, `/admin/reports/trending` |
| | **App Configuration** | Overview, **versions & forced update** (min supported / latest per platform, store links), **maintenance mode**, **languages** (add, edit, enable/disable, default, delete). | `/admin/app-settings`, `/admin/languages` |
| Users & Growth | **Users** | Search, role/status filters, details, disable/enable and role change (never on your own account). | `/admin/users` |
| | **Referrals** | Totals, 7/30-day activity, top referrers, daily trend, searchable list, revoke (with confirmation). No rewards are modelled. | `/admin/referrals` |
| | **Subscriptions** | *Plans* and *Subscribers* (manual grant, cancel). | `/admin/subscription-plans`, `/admin/subscriptions` |
| | **Revenue** | Totals (all time / month / year / range), daily, monthly and yearly charts, breakdown by store and plan, transaction history with CSV export. **Estimates from plan reference prices of store-verified purchases** (no payment amounts are stored); shows which backend integrations are still missing. | `/admin/revenue/*` |
| Engagement | **Notifications** | Draft, send to all or chosen users, history with honest delivery states. | `/admin/notifications` |
| | **Feedback & Support** | Messages from the app: filter by status/type/search, open, set status, internal note, delete (with confirmation). | `/admin/feedback` |
| Analytics | **Reports** | Registered users, app usage, filter usage, **filter analytics** (views, applied, photos, apply rate per filter), **trending filters**, downloads. | `/admin/reports/*` |
| System | **Settings** | Five sections, below. | `/admin/me/*`, `/admin/app-settings`, Supabase Auth |

### Settings

| Section | Contents |
|---|---|
| **Admin Profile** | Profile picture (upload / remove), display name, account details, **change email** through Supabase's confirmation link. |
| **Appearance** | Light, Dark, System default. Applied instantly, remembered in this browser and saved to your account. |
| **Notifications** | In-panel highlights (important alerts, new users, feedback, subscriptions, referrals; they really control the dashboard's "Needs your attention" list) and email preferences. |
| **Application** | App name and logo, support email, website and social links, Terms and Privacy URLs, maintenance mode, minimum supported version and forced update. (The same maintenance and version sections also appear under App Configuration: one record, one set of components.) |
| **Security** | Change password (re-checks the current one), email a reset link, sign out other sessions. |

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

## Dashboard layout and top bar

The dashboard follows the reference design: banner, nine headline tiles (with coloured icons), **User Growth**
(7/14/30 days), **Filter Usage** donut, **Quick Actions**, **Recent Users**, **Top Filters (30 days)**, then the
trend charts and subscription/event cards. Every figure comes from `/admin/dashboard` and
`/admin/dashboard/insights`.

- **Trend badges** (the green "+25%") appear only when the backend data allows a real comparison: new users
  vs the previous 7 days, total users vs before this week. In the first week, with nothing to compare against,
  there is no badge rather than a made-up "+100%".
- **Filter Usage donut:** top filter vs all other `filter_applied` events in the last 30 days. With no usage it
  shows an empty ring and "0 Total Uses".
- **Search** (top bar) looks up users, filters and categories as you type and opens the matching page.
- **Bell** lists what needs attention (open feedback, maintenance/forced update on, filters missing files,
  subscriptions about to expire, new users/referrals), filtered by your Notifications settings. The red dot
  and the badge on *Feedback & Support* are real counts, hidden when there is nothing to show.
- **Menu button** hides/shows the sidebar on large screens (remembered) and opens the drawer on small ones.
- **Quick Actions** open the Add filter / Add category / New notification dialogs directly (`?new=1`).

### Banner image

The banner shows `public/dashboard-banner.jpg` (an optimized copy of the supplied artwork; the original PNG is in `../docs/brand/dashboard-banner.png`) as is: the artwork carries the name, tagline and feature tiles
(recommended size 2172 x 724, ratio 3:1; it scales to the page width). If that file is missing, a built-in
banner with the logo, name and a *Manage Filters* button is shown instead, so nothing breaks.

## Branding

The New Looks logo is bundled with the panel (`public/logo.png`, `favicon.png`, `apple-touch-icon.png`):
sidebar, login and reset-password pages, and the browser tab. The logo is a rounded blue square on a
transparent background (a faint ring keeps it visible on the blue sidebar). The *Application -> Logo* upload in Settings is separate: it is
the logo the customer app reads from `GET /app/config`. The original artwork is in `../docs/brand/`.

### Sign-in page

The sign-in and reset-password pages use the supplied artwork (`public/login-bg.jpg`, 1710x920). The artwork
shows a login card in its centre; that baked-in card was painted out (see `../docs/brand/login-design-original.png`
for the untouched design) and the real form takes its place. The card is sized from the artwork's own ratios
(522px of 1710px, scaled like `background-size: cover`) and placed slightly above centre as in the design, so it
lines up at any screen size up to a 620px cap; its text scales with it. On phones it is a plain centred card.
The page always uses the light palette, even when the admin picked the dark theme.

## Account security (Supabase Auth)

Email and password changes go straight to Supabase Auth with the anon key; FastAPI never sees a
password. Changing either first signs in again with the **current password** (it must be correct, and
the fresh token also satisfies Supabase's "secure password change" rule); the extra session is closed
again with `scope=local`, so you are never signed out elsewhere by accident. Changing the email sends
a confirmation link and the address changes only once it is opened; the database copy
(`profiles.email`) follows through the existing trigger.

**Password reset** emails a link that returns to `/reset-password` on this panel. For that to work, add
`<panel origin>/reset-password` (for example `http://localhost:5173/reset-password` and the production
URL) to **Authentication -> URL Configuration -> Redirect URLs** in the Supabase dashboard.

Session management is limited to what Supabase offers: end every other session, or end this one.
Supabase does not list individual devices.

## Settings that reach the customer app

The app reads `GET /api/v1/app/config` (no sign-in): app name, logo, support/links, maintenance mode and
message, per-platform `min_supported` / `latest` versions with store links, `force_update`, and the active
languages. **Meaning of the version fields:** a client below `min_supported` must update; with
`force_update` on, a client below `latest` must update too, otherwise it is only offered the update.
The backend does **not** itself block customer requests during maintenance or for old versions; the app
has to honour these values (see "Known limits").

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

- `npm test`: 177 tests (including the Hairstyles, Beards & Moustaches and Revenue helpers and pages): API client, auth controller, utilities, theme logic, settings/password/email
  validation, the security service (password and email change order of operations, reset token handling,
  session scopes), Supabase Auth calls, upload flows (signed URL -> storage -> save), dashboard alert
  rules, and server-rendered components (sidebar groups and order, every page's loading state, the
  five Settings sections, tabs, toggles, dark-theme tokens, responsive CSS).
- `npm run test:integration`: 49 tests of the **real services and auth controller against the real
  FastAPI backend and PostgreSQL**, in three files: `admin_flow` (25, the original modules),
  `admin_styles_revenue` (8: hairstyles, beards & moustaches and revenue) and
  `admin_enhancements` (16: settings, public config, logo and avatar uploads through the signed-URL
  flow, languages, asset management, featured, analytics/trending/insights from real events, feedback,
  referrals, admin account and preferences, and 403 for customers on every new route).
  Supabase Auth and Storage are local stand-ins (`test/integration/`), not Supabase.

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
- **Supabase Auth account flows are tested only against a mocked client.** Password change, email change,
  reset email and "sign out other sessions" call Supabase's documented endpoints (`PUT /user`, `POST
  /recover`, `POST /logout?scope=`), but they have never run against a real Supabase project (the local
  Auth stand-in does not implement them). Verify them once against the real project. Email change and
  reset also depend on the project's email templates/SMTP and the redirect URL above.
- **Email notification preferences are saved but nothing is emailed:** the backend has no email provider.
  The Notifications section says so.
- **The customer app does not use the new settings yet.** `GET /app/config`, `GET /filters/featured` and
  `POST /feedback` exist and are tested, but the Flutter app has not been changed to call them, so
  maintenance mode, forced update, languages, featured filters and feedback have no effect in the app
  until it does.
- **Revenue figures are estimates.** No payment amounts are stored anywhere: the Revenue page counts store-verified
  subscriptions at their plan's reference price (manual grants excluded, currencies never summed), and is empty until
  Google Play / App Store verification is configured. Renewals and refunds are not tracked. The page lists the
  missing integrations (a payment ledger fed by store notifications); see `docs/ADMIN_REVENUE_STYLES.md`.
- **Hairstyles / Beards & Moustaches:** new items there are 3D (`.glb`) uploads; 2D picture filters are still added in Filter
  Management. The migration `20261223100000_beard_style.sql` must be applied to the project (after a `--dry-run` review) before
  deploying the backend. To replace a model, upload a new one and remove the old.
- **Feedback has no reply channel.** Admins set a status and an internal note; customers are not emailed.
- **Theme:** the saved account theme is applied on sign-in and overrides a different local choice.
