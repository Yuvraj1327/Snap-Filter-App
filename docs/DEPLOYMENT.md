# Deployment guide

This document **prepares** a release. Nothing here has been executed against production: no
deployment, store submission, signing or production-database change has been made. Every command below
is for you (or an agreed engineer) to run deliberately, in the order given.

Hosting providers are **not** chosen by the project. Each section says what the component needs, so any
provider that meets those needs works. Fill in provider-specific steps once you pick one.

## 0. Order of operations

1. Supabase production project (database, auth, storage)
2. FastAPI backend (needs the Supabase values)
3. Admin panel and website (need the backend URL / Supabase anon key)
4. Mobile apps (need the backend URL, Supabase anon key, Firebase and AdMob values)
5. Store submissions

Keep three environments separate: `dev` (local), `staging` (optional, strongly recommended: a second
Supabase project and backend), `prod`. Never point a staging or local build at production data.

## 1. Supabase production project

Required: a Supabase project created by you, in the region closest to your users.

1. **Back up first.** Supabase Dashboard → Database → Backups (or `pg_dump` with the connection string).
2. **Dry-run the migrations on a fresh/staging project** before production:
   ```bash
   supabase link --project-ref <staging-ref>
   supabase db push --dry-run     # lists what would run
   supabase db push
   ```
   The nine files in `supabase/migrations/` are additive (create types, tables, indexes, policies,
   buckets). They contain no `DROP` of existing user data. Review the dry-run output anyway.
3. **Apply to production only after you approve it**, using the same two commands against the production
   `--project-ref`. Never run migrations from a machine that has production credentials in a shared shell.
4. **Auth** (Dashboard → Authentication): enable the sign-in methods the app implements (check
   `mobile/lib/features/auth`; no social-login provider code exists yet), set *Site URL* and add the mobile deep-link and admin/website URLs to *Redirect URLs*,
   enable email confirmation, set password rules, and configure SMTP (the built-in mailer is rate limited
   and not for production).
5. **First admin**: sign up normally, then promote that one user from the SQL editor with the statement
   in `admin/README.md` ("Admin role requirement": `update public.profiles set role = 'admin' where id = (select
   id from auth.users where email = '<that user>')`). Do not ship a default admin account.
6. **Storage**: buckets `filter-assets` and `filter-previews` are private and created by the migration.
   Known gap: the `filter-assets` bucket has **no file-size or MIME limit** because the AR asset format
   is not chosen yet. Set `file_size_limit` and `allowed_mime_types` once the AR SDK decides the format
   (the backend validates uploads independently).
   The `profile-photos` bucket (customer profile pictures; private, 2 MiB, images only) is created by
   migration `20261211130000_customer_settings.sql` together with the new `profiles` columns and the
   `user_preferences` table. It has not been applied to any hosted project: dry-run it first.
7. **Keys**: the anon/publishable key goes in the admin and mobile builds. The **service-role key and DB
   URL are server-only** and go only in the backend host's secret store. Customer account deletion also
   needs `SUPABASE_ANON_KEY` **and** the service-role key on the backend (password re-check + auth-user
   delete); without them the endpoint answers 503.
   In the Supabase dashboard (Auth > Sign In / Providers > Email) turn on **"Require current password when
   updating"** to match `supabase/config.jsonc` (`require_current_password`), so a password change cannot
   be done with only a stolen session.
8. Re-run the schema/RLS audit against the new project (read-only queries; see `docs/DATABASE.md`).

## 2. FastAPI backend

Needs: a host that runs a container or a Python 3.11 process, HTTPS termination, and a secret store.

**Container (preferred):** `backend/Dockerfile` (not built in the validation environment, because Docker
was unavailable, so do a first build in CI or on a machine with Docker and run `/health` against it).
```bash
cd backend
docker build -t new-looks-api .
docker run --rm -p 8000:8000 --env-file <your-prod-env-file> new-looks-api
curl -fsS http://localhost:8000/health
```
**Without Docker:**
```bash
python3.11 -m venv .venv && .venv/bin/pip install -r requirements.txt
APP_ENV=prod .venv/bin/uvicorn app.main:app --host 0.0.0.0 --port "${PORT:-8000}" \
  --proxy-headers --forwarded-allow-ips='*' --no-server-header --workers 2
```
Set `--forwarded-allow-ips` to your proxy's address instead of `*` if it is known.

**Required environment** (names only; see `backend/.env.example` for the full list and comments):

| Variable | Notes |
|---|---|
| `APP_ENV=prod` | disables `/docs` and `/openapi.json`; enables the startup safety check |
| `DEBUG=false` | |
| `SUPABASE_URL` | must be `https://` |
| `SUPABASE_DB_URL` | server-only secret; use the transaction pooler string on IPv4/serverless hosts |
| `SUPABASE_SERVICE_ROLE_KEY` | server-only secret |
| `SUPABASE_JWT_SECRET` | only for legacy HS256 projects; leave empty for asymmetric (JWKS) projects |
| `CORS_ORIGINS` | comma-separated **https** origins of the admin panel and website; no `localhost`, no `*` |
| `PUSH_PROVIDER=fcm` + `FCM_SERVICE_ACCOUNT_JSON`/`_FILE` | otherwise "send notification" answers 503 |
| `GOOGLE_PLAY_PACKAGE_NAME` + `GOOGLE_PLAY_SERVICE_ACCOUNT_JSON`/`_FILE` | otherwise Play purchases answer 501 |
| `APPLE_BUNDLE_ID`, `APPLE_ISSUER_ID`, `APPLE_KEY_ID`, `APPLE_PRIVATE_KEY`/`_FILE` | otherwise App Store purchases answer 501 |

**Startup safety check:** with `APP_ENV=prod` the app **refuses to start** (and prints which setting is
wrong, never a secret value) if Supabase URL is not https, DB URL or service key is missing, CORS is empty
or contains localhost/`*`/non-https origins, or `DEBUG` is on. Treat a failed start as the check working.

**After deploy** (read-only): `GET /health` → 200, `GET /health/ready` → 200 (database reachable),
`GET /docs` → 404. The repo script `backend/scripts/smoke_production.py` runs the same style of checks
against a throwaway local database and must not be pointed at production.

**Not implemented:** request rate limiting. Put the API behind a gateway/WAF or reverse proxy that
rate-limits `/api/v1/auth/*` and purchase verification before launch.

## 3. Admin panel (`admin/`)

Static single-page app. Build, then host the `admin/dist/` folder on any static host.
```bash
cd admin
cp .env.example .env     # set VITE_APP_ENV=prod, VITE_API_BASE_URL, VITE_SUPABASE_URL, VITE_SUPABASE_ANON_KEY
npm ci && npm run build
```
- All `VITE_*` values are **public** (baked into the bundle). Only the anon key belongs here.
- Configure the host to serve `index.html` for unknown paths (SPA fallback), since routes are client-side.
- Serve over HTTPS and add this origin to the backend's `CORS_ORIGINS` and to Supabase Redirect URLs.
- Recommended response headers: `X-Content-Type-Options: nosniff`, `Referrer-Policy: same-origin`,
  `X-Frame-Options: DENY` (or CSP `frame-ancestors 'none'`), and a CSP allowing only the API and Supabase
  origins. The admin is gated by the backend's `require_admin`; hiding the URL is not a control.

## 4. Website (`website/`)

Static Astro site. Build, then host `website/dist/`.
```bash
cd website
cp .env.example .env     # set PUBLIC_SITE_URL and the values you actually have
npm ci && npm run build
```
- **`PUBLIC_SITE_URL` is required for production.** Without it every page is `noindex`, `robots.txt`
  disallows crawling and the sitemap is empty (deliberate, to prevent indexing a preview).
- Store buttons say "Coming soon" until `PUBLIC_GOOGLE_PLAY_URL` / `PUBLIC_APP_STORE_URL` are real
  published store URLs.
- Legal pages show nothing invented: provide counsel-approved text in `src/content/legal/*.md` or set
  `PUBLIC_TERMS_URL` / `PUBLIC_PRIVACY_URL`. **App stores require a privacy policy URL**; publish it first.
- Company, contact and support values are all optional and shown only when set.
- Known: `npm audit` reports advisories in Astro 6.x whose fix is Astro 7, which needs Node ≥ 22.23.4.
  The build was validated on Node 22.12. Upgrade Node, then `npm i astro@latest`, rebuild and retest.
  The site is static (no server runtime ships), which limits exposure, but resolve before launch.

## 5. Mobile app (`mobile/`)

### 5.1 Values you must supply (none are in the repo)
- **Application ID / bundle ID.** The placeholder `com.example.snap_filter_app` (Android) and
  `com.example.snapFilterApp` (iOS) **must be changed before the first upload**; it cannot be changed
  after publishing. Edit `android/app/build.gradle.kts` (`namespace`, `applicationId`) and the iOS
  project's bundle identifier, then align the Firebase app registrations and backend
  `GOOGLE_PLAY_PACKAGE_NAME` / `APPLE_BUNDLE_ID`.
- `mobile/.env` (passed as `--dart-define-from-file`): `APP_ENV=prod`, `API_BASE_URL`, `SUPABASE_URL`,
  `SUPABASE_ANON_KEY`, `AUTH_REDIRECT_URL`, `FIREBASE_*`, `ADMOB_BANNER_*`, support/terms/privacy URLs,
  etc. (full list in `mobile/lib/config/app_config.dart`). None of these is a secret.
- **AdMob app IDs** (production): Android via the `ORG_GRADLE_PROJECT_ADMOB_APP_ID` environment variable
  (or `ADMOB_APP_ID` in `~/.gradle/gradle.properties`), iOS in `ios/Flutter/Release.xcconfig`.
  Android release builds fail without it, on purpose, so Google's test ID can never ship.
- Firebase: `google-services.json` / `GoogleService-Info.plist` as your Firebase setup requires; upload the
  APNs key in the Firebase console for iOS push.

### 5.2 Android: Google Play
1. Create an upload keystore **once** and keep it (and its passwords) in a password manager and backup.
   ```bash
   keytool -genkeypair -v -keystore ~/upload-keystore.jks -alias upload -keyalg RSA -keysize 2048 -validity 10000
   ```
2. Create `mobile/android/key.properties` (git-ignored; never commit) with `storePassword`, `keyPassword`,
   `keyAlias`, `storeFile`. When this file is absent the release build is **unsigned** by design.
3. Build:
   ```bash
   cd mobile
   export ORG_GRADLE_PROJECT_ADMOB_APP_ID=ca-app-pub-XXXX~YYYY   # production AdMob app id
   flutter build appbundle --release --dart-define-from-file=.env
   ```
   Output: `mobile/build/app/outputs/bundle/release/app-release.aab`.
4. Play Console: create the app, complete *App content* (privacy policy URL, Data safety form, ads
   declaration since AdMob is used, content rating, target audience), enroll in Play App Signing,
   create in-app subscription products matching the plan rows in the database, link the API service
   account, then upload the AAB to **Internal testing** first. Move to production only after testers pass.
5. The camera permission rationale and data-safety answers must match what the app really does. Review
   them with the final AR SDK, since SDKs collect data.

### 5.3 iOS: App Store (requires a Mac with full Xcode)
Not performed here: Xcode was incomplete in the validation environment, so **no iOS build or IPA was
produced and iOS is unverified**.
1. Install full Xcode, sign in with an Apple Developer account (paid program), create the App ID with
   the Push Notifications capability, and the provisioning profile.
2. `cd mobile && flutter build ipa --release --dart-define-from-file=.env`, then upload with Xcode
   Organizer or Transporter.
3. App Store Connect: app record, privacy "nutrition labels", privacy policy URL, subscriptions in a
   subscription group, screenshots, review notes (provide a demo account), then TestFlight before review.

## 6. Pre-launch checklist (all pending, none done by this project)

- [ ] Real Supabase production project; migrations applied after dry-run and your approval
- [ ] First admin created; no default credentials anywhere
- [ ] Backend deployed with prod env; `/health/ready` green; `/docs` 404
- [ ] CORS origins are exact https origins
- [ ] Rate limiting in front of the API
- [ ] FCM, Google Play and Apple credentials configured and tested with sandbox purchases
- [ ] Application IDs changed from `com.example.*`; keystore created and backed up
- [ ] Real AdMob IDs; Firebase configured per platform
- [ ] AR SDK selected, licensed and integrated; filter assets supplied (0 of 150 integrated today)
- [ ] Physical-device testing: camera permission flow, AR rendering/performance, push, purchases, ads
- [ ] Privacy policy and terms published (counsel-approved) and linked in app, website and both stores
- [ ] Website: `PUBLIC_SITE_URL`, store URLs; Astro/Node upgrade for the audit advisories
- [ ] Monitoring/alerting and a database backup/restore drill
