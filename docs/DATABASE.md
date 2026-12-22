# Database, Auth & Storage (Supabase)

Everything lives in `supabase/`:

```
supabase/
├── config.jsonc               Supabase CLI config (auth settings, local ports)
├── .env.example               CLI-only credentials (access token, project ref, db password)
├── migrations/                forward-only SQL migrations, applied in filename order
└── tests/
    ├── run_local.sh           applies migrations to a throwaway local Postgres + runs all tests
    ├── verify_schema.sql      read-only checks, safe on a real project
    ├── rls_tests.sql          139 RLS / constraint / trigger assertions
    └── support/00_supabase_shim.sql   local stand-in for Supabase's auth/storage schemas (never apply to a real project)
```

## Schema overview

| Table | Purpose | Written by |
|---|---|---|
| `profiles` | One row per auth user: email, full name, language, role (`customer`/`admin`), `is_active`, own `referral_code` | signup trigger; user edits name/language; backend edits the rest |
| `filter_categories` | Filter groups (name, sort order, `is_active`) | admins |
| `filters` | Filter metadata, storage paths, `is_active` | admins |
| `subscription_plans` | Plans: name, reference price, currency, duration, optional Android/iOS product ids | admins |
| `user_subscriptions` | A user's subscription: plan, status, validity window, optional store transaction | backend / admins |
| `referrals` | Referrer → referred relationship and the code used | backend / admins |
| `notifications` | Admin-authored push messages | admins |
| `notification_deliveries` | One row per recipient of a notification (status, error) | backend / admins |
| `user_devices` | Push tokens per user and platform | the user (own rows) |
| `usage_events` | Append-only usage log for reports | backend |
| `app_settings` | The single row (`id = 1`) of app configuration: name, logo, support/links, maintenance mode, per-platform version policy, forced update | admins (via backend) |
| `app_languages` | Languages offered in the app picker; exactly one default (always active) | admins (via backend) |
| `feedback` | Customer feedback / support requests with admin status and note | customers (own, via backend), admins |
| `admin_preferences` | One row per admin: saved theme and notification choices | the admin (via backend) |
| `user_preferences` | One row per customer who changed a setting: `theme` (`light`/`dark`/`system`) and `push_enabled`. Separate from `admin_preferences`; no row means defaults (`system`, push on) | the customer (via backend) |

`filters` also carries `provider` (`overlay_2d`/`snap_lens`/`model_3d`) with `lens_id` + `lens_group_id` for Camera Kit Lens filters (migration `20261221100000`, see `EXPLORE_UNIFIED_LIBRARY.md`), `original_path` (the untouched upload in the private, admin-read/insert-only `filter-originals` bucket; never
overwritten), `kind` (`hair`/`beard`), `placement` and `asset_meta` (jsonb: the automatically generated
face-alignment metadata and processing notes, migration `20261220100000`; all null for filters that were never analysed,
see `FILTER_AUTOPLACEMENT.md`), `is_featured` / `featured_order` / `featured_at` (featured filters), and
`filters.beard_style` (`beard`/`moustache`, nullable; migration `20261223100000`) is an admin-set label for beard-kind filters; when null, a 2D filter's detected `placement.style` is used (see `ADMIN_REVENUE_STYLES.md`).
`profiles.avatar_path` holds an admin's profile picture (`<user_id>/<file>` in `admin-avatars`).
Customer settings add `profiles.phone_number` (optional, format-checked), `profiles.date_of_birth`
(optional, not before 1900) and `profiles.photo_path` (`<user_id>/<file>` in `profile-photos`; kept
separate from the admin `avatar_path`).

### Relationships

```mermaid
erDiagram
  auth_users ||--|| profiles : "id (cascade)"
  filter_categories ||--o{ filters : "category_id (restrict)"
  profiles ||--o{ user_subscriptions : "user_id (cascade)"
  subscription_plans ||--o{ user_subscriptions : "plan_id (restrict)"
  profiles ||--o{ referrals : "referrer_id (cascade)"
  profiles ||--o| referrals : "referred_id (cascade, unique)"
  profiles ||--o{ user_devices : "user_id (cascade)"
  profiles ||--o{ notifications : "created_by (set null)"
  notifications ||--o{ notification_deliveries : "notification_id (cascade)"
  profiles ||--o{ notification_deliveries : "user_id (cascade)"
  profiles ||--o{ usage_events : "user_id (set null)"
  filters ||--o{ usage_events : "filter_id (set null)"
```

Deleting an auth user removes their profile and everything personal (subscriptions,
referrals, devices, deliveries). `usage_events` keep their row with `user_id` set to
null so historical totals survive. A category that still has filters, or a plan that
still has subscriptions, cannot be deleted (`on delete restrict`).

### Notable constraints

- `filters.is_active` defaults to **false** and can only be true when `asset_path` and
  `thumbnail_path` are set. No filter can go live without real files.
- Storage paths must start with the filter id (`<filter_id>/<file>`); storage RLS relies on it.
- `referrals`: a user can be referred once (`referred_id` unique) and never by themself.
- `user_subscriptions`: `expires_at > starts_at`; `platform` and `store_transaction_id`
  are both set (store purchase) or both null (admin grant); a store transaction is unique.
  *Valid now* = `status in ('active','cancelled')` and `starts_at <= now() < expires_at`.
- `notification_deliveries`: unique per (notification, user). `user_devices.push_token` is unique.
- Case-insensitive unique names for categories and plans; language codes (`en`, `hi`, `pt-BR`)
  and referral codes (`^[A-Z0-9]{6,12}$`) are format-checked.
- Every mutable table has an `updated_at` trigger. Indexes cover foreign keys and the
  list/report queries (active filters by category, subscriptions by user/status/expiry,
  deliveries by user, usage events by time/type).

### Deliberately not modelled

Kept out because the requirements do not decide them yet: the AR asset **format**
(no format column), whether any filter or feature is **premium-only** (no `is_premium`),
the **supported language list** (any well-formed code is accepted), and any **payment
provider** specifics. Add them in a later migration once decided.

## Authentication

Supabase Auth handles sign-up, login and tokens; nothing custom is stored for credentials.

- **Profile creation:** trigger `on_auth_user_created` inserts a `customer` profile for every
  new auth user. It reads only `full_name` and `language_code` from the sign-up metadata.
  The role, `is_active` and referral code are never taken from client-supplied data.
- **Email sync:** `on_auth_user_email_changed` keeps `profiles.email` in step with `auth.users`.
- **Admin role management:**
  - `role`, `is_active`, `email` and `referral_code` are not updatable by `authenticated`
    users: the column-level `GRANT UPDATE` covers only `full_name` and `language_code`, and a
    trigger (`guard_profile_protected_columns`) rejects changes to protected columns from
    `anon`/`authenticated` sessions even if grants are widened later.
  - Roles are changed only by the **service role** (the backend, after it has verified the
    caller is an admin) or by the DB owner in the SQL editor. There is no client path to
    become admin, including for admins themselves.
  - `public.is_admin()` reads `profiles` (not JWT claims), so a role change or deactivation
    takes effect immediately without waiting for token expiry.
- **First admin** (run once in the Supabase SQL editor after the owner has signed up):

  ```sql
  update public.profiles set role = 'admin' where email = 'owner@your-domain.com';
  ```

- **Settings in `supabase/config.jsonc`** (local dev; mirror them in the dashboard for the
  hosted project): sign-ups enabled, email confirmation **on**, anonymous sign-ins **off**,
  minimum password length 8 with lower/upper/digit requirement, refresh-token rotation on,
  JWT expiry 3600 s, site URL `http://localhost:5173` (admin dev server).
- **Keys:** only the *anon* key goes to Flutter and React. The *service-role* key and DB password
  stay on the server / developer machine. Never put them in client builds.

## Row Level Security

RLS is enabled on every table in `public` (and `storage.objects`). `anon` has no privileges on
any table. `service_role` bypasses RLS and is used only by the backend. "Admin" below means an
active profile with `role = 'admin'`.

| Table | Customer (authenticated) | Admin |
|---|---|---|
| `profiles` | read own row; update own `full_name`, `language_code` (phone, date of birth and photo are written by the backend) | read all (writes via service role) |
| `filter_categories` | read active | full CRUD |
| `filters` | read active filters whose category is active | full CRUD |
| `subscription_plans` | read active | full CRUD |
| `user_subscriptions` | read own | full CRUD |
| `referrals` | read rows where they are referrer or referred | full CRUD |
| `notifications` | read only those delivered to them | full CRUD |
| `notification_deliveries` | read own | full CRUD |
| `user_devices` | read/insert/delete own; update own `platform`/`push_token` (cannot reassign `user_id`) | none (backend uses service role) |
| `usage_events` | none | read |
| `app_settings` | none | read, update (the row cannot be inserted or deleted) |
| `app_languages` | read active | full CRUD |
| `feedback` | insert and read own (always `open`, no admin note) | read all, update, delete |
| `admin_preferences` | none | read/write own row only |
| `user_preferences` | read own row (writes via backend) | read own row |

Customers have **no** write policy on subscriptions, referrals, deliveries or usage events, so
nothing a client sends can grant a subscription, fake a referral or alter reports. A deactivated
admin is treated as a customer.

Clients are still expected to go through FastAPI (see `ARCHITECTURE.md`); RLS is the safety net
that holds even if a key leaks or an endpoint has a bug.

## Storage

| Bucket | Contents | Visibility | Limits |
|---|---|---|---|
| `filter-assets` | AR filter asset files | private | no MIME restriction (format undecided), global size limit applies |
| `filter-previews` | thumbnails and preview images | private | `image/png`, `image/jpeg`, `image/webp`; 2 MiB |
| `app-branding` | the app logo | private | PNG, JPEG, WebP, SVG; 2 MiB; admins only |
| `admin-avatars` | admin profile pictures, `<user_id>/<file>` | private | PNG, JPEG, WebP; 2 MiB; admins only |
| `profile-photos` | customer profile pictures, `<user_id>/<file>` | private | PNG, JPEG, WebP; 2 MiB; **no** client storage policy: uploads go through backend-issued one-time signed URLs and reads through signed URLs |

- Object key: `<filter_id>/<file name>`; the matching `filters.asset_path / thumbnail_path /
  preview_path` store the same relative path.
- **Read:** an authenticated user can read an object only while its filter *and* category are
  active; admins can read everything. Disabling a filter in the admin panel therefore also
  cuts off download of its files. There are no public URLs.
- **Write:** only admins can upload, replace or delete.
- **Secure delivery mechanism:** the backend issues short-lived **signed URLs** (Step 3/6),
  or a client may download with its own JWT, which the policies above authorise.
- **Account deletion** (customer Settings > Privacy): the backend re-checks the password, then deletes the
  auth user, which cascades to `profiles` and from there to `user_subscriptions`, `referrals`,
  `user_devices`, `notification_deliveries` and `user_preferences`. `usage_events.user_id` and
  `feedback.user_id` are set to NULL (the backend also clears `feedback.contact_email`) and the profile
  photo file is removed. Store billing is not cancelled. Admin accounts cannot use this endpoint.
- Captured user photos are **not** stored in Supabase; they are saved to the device gallery.

## Environment variables

| Variable | Where | Notes |
|---|---|---|
| `SUPABASE_URL` | backend, mobile, admin (`VITE_`) | public |
| `SUPABASE_ANON_KEY` | backend, mobile, admin (`VITE_`) | public; RLS-protected |
| `SUPABASE_SERVICE_ROLE_KEY` | **backend only** | secret; bypasses RLS |
| `SUPABASE_JWT_SECRET` | backend only | secret; or verify via JWKS if the project uses asymmetric signing keys |
| `SUPABASE_BUCKET_FILTER_ASSETS`, `SUPABASE_BUCKET_FILTER_PREVIEWS` | backend | default `filter-assets`, `filter-previews` |
| `SUPABASE_ACCESS_TOKEN`, `SUPABASE_PROJECT_REF`, `SUPABASE_DB_PASSWORD` | `supabase/.env` (developer machine) | CLI only; secret |

## Running migrations

Migrations are forward-only and never drop or rewrite existing data. **Do not push to a live
project without reviewing `--dry-run` output and getting explicit approval.**

```bash
# 0. Test everything locally first (no Docker, no Supabase project; needs `brew install postgresql@16`)
./supabase/tests/run_local.sh

# 1. Link the CLI to the hosted project (uses SUPABASE_ACCESS_TOKEN / SUPABASE_DB_PASSWORD)
cd supabase && cp .env.example .env     # fill in, then export the variables
npx supabase link --project-ref "$SUPABASE_PROJECT_REF"

# 2. Preview, then apply
npx supabase db push --dry-run
npx supabase db push

# 3. Verify the result (read-only). Use the DB connection string from Dashboard -> Connect.
psql "$DB_URL" -v ON_ERROR_STOP=1 -f tests/verify_schema.sql
```

A local Supabase stack (`npx supabase start`, `npx supabase db reset`) also works but needs Docker and
has not been exercised in this environment.

To change the schema, add a **new** timestamped file in `supabase/migrations/`; never edit one that
has been applied to a shared database.

## Manual Supabase Dashboard configuration (not done by migrations)

1. Create the Supabase project (strong database password) and copy the URL, anon key, service-role
   key and JWT settings into each component's `.env`.
2. Authentication → Providers → Email: enable, **Confirm email = on**; disable anonymous sign-ins.
3. Authentication → password strength: minimum 8, require lowercase, uppercase and digits (matches
   `config.jsonc`). `supabase config push` can apply `config.jsonc` auth settings, but it overwrites
   remote settings, so review before running it.
4. Authentication → URL Configuration: production **Site URL** and the allowed redirect URLs,
   including the mobile deep-link scheme (to be defined with the app's bundle id).
5. Authentication → SMTP: configure the client's SMTP sender for production. Supabase's built-in
   mailer is rate-limited and for testing only. Customise the email templates with the branding.
6. Create the owner account (Authentication → Users), then promote it with the SQL above.
7. Run the migrations, then `verify_schema.sql`.
8. Optional hardening: Settings → Data API → keep only `public` exposed (clients use FastAPI).
