# Snap Filter App
Snapchat-style camera app with real-time AR filters (target: 150 custom
filters), plus an admin panel and an application website. A UC App Studio
project.

> Status: Steps 1 (project setup), 2 (Supabase database, auth, RLS, storage), 3
> (FastAPI backend, see `backend/README.md`) and 4 (Flutter foundation and authentication,
> see `mobile/README.md`) are done. Step 5 delivered the camera and face-tracking foundation;
> Step 6 delivered the filter browsing/caching/switching system and photo capture, gallery saving
> and picking. Step 7 added languages (English/Hindi), referrals, subscriptions (store purchase +
> backend verification), push notifications, Google Ads and help/about/legal screens: implemented and
> tested with fakes, **not yet run against real store/Firebase/AdMob accounts** (see `mobile/README.md`).
> The AR SDK is **not** selected and no filter assets exist: **0 of 150 filters are
> integrated** and filters cannot be rendered yet (see `docs/AR_SDK_EVALUATION.md` and
> `docs/FILTER_INTEGRATION_STATUS.md`).
> Step 8 built the React admin panel (login with backend-verified admin role, dashboard, filters,
> categories, users, subscriptions, notifications, reports; see `admin/README.md`): tested against
> the real backend with local Supabase stand-ins, **not yet connected to a real Supabase project
> or viewed in a browser**.
> Step 9 built the public website (Astro; 7 pages, store links and contact details configurable, see
> `website/README.md`): tested in code, **no store links, contact details, legal text or real logo supplied yet**.
> Step 10 (final testing/optimization/deployment preparation): all suites green, release builds validated,
> deployment guide in [`docs/DEPLOYMENT.md`](docs/DEPLOYMENT.md). **Nothing has been deployed or published.**
> Still pending: iOS build (needs Xcode), physical-device camera/AR checks, AR SDK and the 150 filter assets,
> real Supabase/Firebase/store/AdMob accounts, and signing credentials (the validation AAB is unsigned).

## Technology stack

| Component | Technology |
|---|---|
| Customer mobile app | Flutter (Dart), Android + iOS |
| Admin panel | React.js (Vite) |
| Backend API | FastAPI (Python) |
| Database / Auth / Storage | Supabase (PostgreSQL, Supabase Auth, Supabase Storage) |
| Application website | Astro (static site, approved in Step 9) |
| AR/camera SDK | Camera: `camera` plugin; face tracking: Google ML Kit (free, 2D). **AR SDK: not decided**, evaluated in `docs/AR_SDK_EVALUATION.md`, awaiting approval |

## Directory structure

```
snap-filter-app/
├── mobile/      Flutter app            → mobile/README.md
├── backend/     FastAPI API            → backend/README.md
├── admin/       React admin panel      → admin/README.md
├── supabase/    SQL migrations, auth config, RLS tests → docs/DATABASE.md
├── website/     Astro static website  → website/README.md
├── docs/
│   ├── ARCHITECTURE.md   component responsibilities, communication, API/error conventions
│   ├── DATABASE.md       schema, auth, RLS policies, storage, migrations
│   └── CONVENTIONS.md    naming and coding rules
├── .gitignore
└── README.md
```

## Prerequisites

| Tool | Version used |
|---|---|
| Flutter SDK | 3.38+ (Dart 3.10+); Android Studio/SDK for Android, Xcode for iOS |
| Python | 3.11+ |
| Node.js / npm | 22+ / 10+ |
| Supabase project | Created by the client/developer (needed to apply migrations to a hosted DB) |
| PostgreSQL 15+ client/server binaries | Only to run `supabase/tests/run_local.sh` (`brew install postgresql@16`) |

## Environment configuration

Each component has its own `.env.example`. Copy it to `.env` and fill it in.
`.env` files are git-ignored. Use real credentials only locally; never commit them.

| Component | File | Contains |
|---|---|---|
| backend | `backend/.env.example` | Supabase URL, anon key, **service-role key**, JWT secret, bucket names, CORS origins |
| mobile | `mobile/.env.example` | `API_BASE_URL`, Supabase URL + **anon** key, support/website/Instagram |
| admin | `admin/.env.example` | `VITE_API_BASE_URL`, Supabase URL + **anon** key |
| website | `website/.env.example` | `PUBLIC_SITE_URL`, store URLs, contact details, company info, legal URLs (all optional, public) |
| supabase CLI | `supabase/.env.example` | access token, project ref, DB password (developer machine only) |

The service-role key lives **only** in `backend/.env`.

## Run locally

```bash
# 1. Backend — http://localhost:8000  (docs at /docs)
cd backend
python3 -m venv .venv && source .venv/bin/activate
pip install -r requirements-dev.txt
cp .env.example .env
uvicorn app.main:app --reload --port 8000

# 2. Admin panel — http://localhost:5173
cd admin
cp .env.example .env
npm install
npm run dev

# 3. Mobile app
cd mobile
cp .env.example .env
flutter pub get
flutter run --dart-define-from-file=.env
```

Checks: `pytest` (backend), `npm run lint && npm test && npm run build` (admin), `npm test` (website),
`flutter analyze && flutter test` (mobile), `./supabase/tests/run_local.sh` (database).

## Database

```bash
./supabase/tests/run_local.sh      # migrations + RLS tests on a throwaway local Postgres
cd supabase && npx supabase link --project-ref <ref>
npx supabase db push --dry-run     # review first; apply with `db push` only after approval
```

Full details (schema, RLS, storage, manual dashboard setup): [docs/DATABASE.md](docs/DATABASE.md).

## Documentation

- [Architecture](docs/ARCHITECTURE.md)
- [Database, auth, RLS & storage](docs/DATABASE.md)
- [Conventions](docs/CONVENTIONS.md)
- [Deployment guide and pre-launch checklist](docs/DEPLOYMENT.md)


.
