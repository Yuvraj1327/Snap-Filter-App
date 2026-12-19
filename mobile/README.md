# Mobile App (Flutter)

Customer app for Android and iOS. See the [root README](../README.md) and
[architecture doc](../docs/ARCHITECTURE.md).

Status: app foundation and authentication (Step 4), the camera and face-tracking foundation
(Step 5), the filter system and photography features (Step 6), and the additional customer features
(Step 7: languages, referrals, subscriptions, push notifications, Google Ads, help/about/legal).
Screens: splash, login, sign up, email verification, home, profile (view/edit), settings, language,
refer & invite, subscription, notifications, help & support, about, terms, privacy, camera (with the
filter browser), gallery.
**No AR SDK is integrated and no filter assets exist, so 0 of 150 filters are integrated and filters
cannot be rendered or saved into photos** (see [AR SDK evaluation](../docs/AR_SDK_EVALUATION.md) and
[filter integration status](../docs/FILTER_INTEGRATION_STATUS.md)). The Step 7 features are
implemented and unit/widget-tested with fakes, but **none has been run against a real store, Firebase
project or AdMob account** (they need the credentials listed under "Step 7: required external setup").

## Setup

Requirements: Flutter 3.38+ (Dart 3.10+).

```bash
cd mobile
cp .env.example .env            # fill in real values; .env is git-ignored
ln -s ../../.env assets/env/app.env   # once: lets a plain `flutter run` read .env (debug only)
flutter pub get
flutter run                     # pick a device; no extra flag needed
```

**How the settings reach the app.** They are read at build time. `--dart-define-from-file=.env` always works and
always wins. For local development, `assets/env/app.env` (a git-ignored link to your `.env`, see
`assets/env/README.md`) is bundled in **debug/profile** builds and fills in any setting that was not defined, so a
plain `flutter run` (or the IDE Run button) works. **Release builds never read it**: build them with
`--dart-define-from-file=.env` (or CI secrets). Without the link (fresh clone, CI) the app simply reports
"App configuration is missing".

### Environment variables

Compile-time values, read only by `lib/config/app_config.dart`. They are baked into the
app binary, so they are **public**: only the Supabase client key belongs here, never
the service-role key or the database URL.

| Variable | Required | Purpose |
|---|---|---|
| `API_BASE_URL` | yes | FastAPI base URL without `/api/v1`. Android emulator: `http://10.0.2.2:8000`; iOS simulator: `http://localhost:8000`; production must be `https` |
| `SUPABASE_URL` | yes | Supabase project URL |
| `SUPABASE_ANON_KEY` | yes | Public client key (legacy `anon` key or the newer `sb_publishable_...` key) |
| `AUTH_REDIRECT_URL` | no | Deep link opened by the email-verification link (see below) |
| `APP_ENV` | no | `dev` / `staging` / `prod` |
| `SUPPORT_EMAIL`, `SUPPORT_URL`, `WEBSITE_URL`, `INSTAGRAM_URL`, `COMPANY_NAME` | no | Help & Support and About Us. An empty value hides that entry |
| `TERMS_URL`, `PRIVACY_URL` | no | Public URLs of the **approved** legal documents. Empty = a "will be published" placeholder; the app contains no legal text |
| `REFERRAL_LINK_BASE` | no | Invite link base (`?code=` is appended). Empty = share the code only |
| `FIREBASE_API_KEY`, `FIREBASE_APP_ID`, `FIREBASE_MESSAGING_SENDER_ID`, `FIREBASE_PROJECT_ID` | for push | Public Firebase client identifiers; all four are needed, otherwise the app reports push as not set up |
| `ADMOB_BANNER_ANDROID/IOS`, `ADMOB_INTERSTITIAL_ANDROID/IOS` | prod only | Production ad **unit** ids. Ignored outside `APP_ENV=prod` |
| `ADS_INTERSTITIAL_EVERY_PHOTOS`, `ADS_INTERSTITIAL_MIN_MINUTES` | no (3, 3) | Interstitial pacing |

If a required value is missing the app shows an on-screen message instead of crashing.

### Supabase configuration

- Use the project created from `supabase/migrations` (Step 2). The profile row is created
  by the `handle_new_user()` trigger from the `full_name` sent at sign-up.
- Auth > Providers > Email must be enabled. "Confirm email" may be on or off; the app
  handles both. With it on, sign-up ends on a "Verify your email" screen with
  resend and back-to-login actions.
- The password policy in `supabase/config.jsonc` (min 8, upper + lower + digit) is mirrored
  by the form validators; Supabase remains the authority.
- Optional deep-link verification: set `AUTH_REDIRECT_URL` (e.g. `yourscheme://login-callback`),
  add it to Auth > URL Configuration > Redirect URLs, and register the URL scheme in
  `android/app/src/main/AndroidManifest.xml` and `ios/Runner/Info.plist`. Without it, users
  verify in the browser (Supabase Site URL) and then log in. The scheme depends on the final
  bundle id, so it is not pre-registered.

### Backend API configuration

The app calls the FastAPI backend (`backend/`, Step 3) under `/api/v1` with
`Authorization: Bearer <Supabase access token>`. Endpoints used in this step:
`GET /users/me/profile` and `PATCH /users/me/profile`. The backend must be running and
configured with the same Supabase project (see `backend/README.md`).

### Android and iOS requirements

- **Android:** Android SDK with accepted licences (`flutter doctor --android-licenses`),
  min SDK from Flutter's default. The `INTERNET` permission is in the main manifest. Cleartext
  http is allowed in **debug builds only** (for `http://10.0.2.2`); release builds need an https API.
- **iOS:** macOS with full Xcode, CocoaPods, iOS 13+. App Transport Security allows plain http to
  localhost/local network only; production API must be https. Bundle id is `com.newlooks.hairbeard`;
  iOS signing (team, certificates, profiles) still has to be set up in Xcode.
- Application id (Android) and bundle id (iOS) are both `com.newlooks.hairbeard`. The Dart package name
  stays `snap_filter_app` (it only appears in imports).

## Run, test, build

```bash
flutter run                                  # run (needs the assets/env/app.env link, see above)
flutter run --dart-define-from-file=.env     # run, passing the settings explicitly
flutter analyze                              # lints
flutter test                                 # unit + widget tests (no network)
flutter build apk --debug --dart-define-from-file=.env

# Release-mode APK to install and test on a phone (Google's TEST AdMob id, debug-signed). A plain
# `flutter build apk` stops on purpose: a release build must never ship the test AdMob id by accident.
flutter build apk --release --dart-define-from-file=.env \
  -P ADMOB_APP_ID=ca-app-pub-3940256099942544~3347511713 -P DEBUG_SIGNED_RELEASE=true
# Store release: use your real AdMob app id and android/key.properties instead (docs/DEPLOYMENT.md).
```

Extra verification scripts (use the backend virtualenv; need `brew install postgresql@16`):

```bash
# Real ApiClient against the REAL FastAPI backend + throwaway PostgreSQL
../backend/.venv/bin/python test/integration/run_against_local_backend.py

# Full app on an Android emulator/device: UI -> stand-in Supabase Auth -> REAL backend -> REAL database
../backend/.venv/bin/python test/integration/run_on_device.py emulator-5554
```

The on-device run uses `test/integration/fake_supabase_auth.py`, a minimal stand-in for Supabase
Auth. It verifies the app and backend, **not** Supabase itself; do a final pass against the real project.

## Camera and AR foundation (`lib/features/camera/`)

What works: full-screen live preview, front/back switching, flash (back camera, when supported),
photo capture and saving to the gallery (below), permission-denied / restricted / no-camera / error screens,
camera release when the app is backgrounded or the screen is left, and a face-tracking pipeline
(Google ML Kit, free, on-device) with loss/recovery handling. Tracking only runs when needed
(an active filter or the developer overlay) to save CPU and battery, and the analysed frame rate adapts
to the device.

What does not exist yet: any AR filter rendering. `ArEngine` is an interface; the shipped implementation
(`UnconfiguredArEngine`) refuses to apply filters and draws nothing. ML Kit gives 2D landmarks, contours, head
pose and tracking ids only, **not a 3D face mesh**. The face-landmark overlay (tracking debug button, non-production
builds only) is a diagnostic, not a filter. Photos taken with a filter selected are refused (nothing is saved)
until an engine can composite the filter into the image.

| Layer | Files |
|---|---|
| Camera hardware | `data/camera_service.dart`, `data/camera_plugin_service.dart` (`camera` plugin) |
| Permissions | surfaced as `CameraFailure` by the service; `presentation/camera_status_views.dart` (Allow / Open settings) |
| Face detection + tracking | `data/face_tracker.dart`, `data/mlkit_face_tracker.dart`, `ar/face_tracking_stabilizer.dart`, `ar/adaptive_throttle.dart` |
| AR engine boundary | `ar/ar_engine.dart`, `ar/unconfigured_ar_engine.dart`, `domain/ar_models.dart` |
| Rendering geometry | `ar/face_coordinate_mapper.dart` (image to screen, cover-fit + mirror), `ar/face_debug_painter.dart` |
| Filter assets | `data/filter_asset_loader.dart` (interface), `features/filters/data/api_filter_asset_loader.dart` |
| Coordination + UI | `application/camera_controller.dart`, `presentation/camera_screen.dart` |

Platform setup:

- **Android:** `CAMERA` permission and optional camera features in the manifest; minSdk is Flutter's default (24),
  above the plugins' minimum (CameraX 24, ML Kit 21). No microphone permission (photos only).
- **iOS:** `NSCameraUsageDescription` in `Info.plist`; deployment target raised to **15.5** (required by ML Kit) in the Xcode
  project and a new `ios/Podfile` (`platform :ios, '15.5'`). These iOS changes are **untested** (no full Xcode on the
  development Mac). ML Kit support on Apple-silicon *simulators* is unverified; use a physical iPhone.
- On-device check on Android: `python3 test/integration/run_camera_on_emulator.py emulator-5554` (needs a booted emulator or
  device; it taps the real permission dialog). Emulator results are not physical-device results, and the emulator has no real face.

## Filters and photography (Step 6)

**Filter system** (`lib/features/filters/`, SDK-independent)

- `data/filter_repository.dart` reads `GET /categories` and `GET /filters` (all pages, 100 per page, so 150+ filters
  work), cached in memory for 45 minutes (shorter than the 1 h signed thumbnail URLs). Only active filters in active
  categories ever arrive; the backend enforces that. A new filter in the database appears with no app change.
- `data/filter_asset_cache.dart` downloads a filter's AR asset **only when selected**, to the app cache directory,
  keyed by filter id + backend `version` (an edited filter is re-downloaded, the old file removed). Downloads are atomic
  (`.part` then rename), de-duplicated, and bounded (12 files / 150 MB, least recently used evicted). It stores any file format,
  and uses its own HTTP client so the user's bearer token is never sent to storage URLs.
- `presentation/filter_browser.dart`: horizontal category chips, a horizontal thumbnail strip with a "None" tile, a selection ring,
  a per-tile loading indicator, and loading / empty / error (Try again) states. Thumbnails decode at thumbnail size.
- Selecting a filter (`CameraScreenController.selectFilter`) never restarts the camera; the last tap wins; on failure the previous filter
  stays and a message explains (offline, or "no longer available" when the backend returns 404, which also refreshes the catalog).
  If the engine cannot render, nothing is downloaded and the browser says the AR engine is not set up.

**Photography** (`lib/features/gallery/`)

- Capture: `capture()` takes the still, then **no filter:** `PhotoProcessor` bakes EXIF rotation into the pixels and mirrors front-camera
  photos (JPEG q95, in an isolate); **filter active:** `ArEngine.composeCapture` must return the rendered image, otherwise capture fails and
  **nothing is saved** (an unfiltered image is never saved in place of a filtered one). The result is validated (complete JPEG/PNG) and saved.
- Saving (`data/gallery_saver.dart`, the `gal` plugin): album "New Looks", unique names `NewLooks_yyyyMMdd_HHmmss_<ms><n>.jpg`.
  Android 10+ writes through MediaStore without any storage permission; Android 9 and below use `WRITE_EXTERNAL_STORAGE`
  (declared with `maxSdkVersion=28`, matching the camera plugin); iOS asks for add-only photo access (`NSPhotoLibraryAddUsageDescription`).
  Denied permission, full storage and unsupported formats have specific messages; denied access offers a Settings shortcut.
  **Photos stay on the device; nothing is uploaded.**
- Gallery screen (`/gallery`, from Home and the camera): "Choose from gallery" uses the system picker (`image_picker`; no broad storage permission),
  validates the real file type by its bytes (JPEG, PNG, WebP, GIF; HEIC on iOS only), shows empty / denied / unsupported states, and
  "Open photos app" jumps to the device gallery where photos saved by this app live.

Dependencies added: `gal`, `image_picker`, `image`, `path_provider`, `path`. Backend: no API changes.

Not verified: filtered capture and any real filter (none exist); iOS (no Xcode on the development Mac); any physical device.

## Additional customer features (Step 7)

| Feature | Where | Notes |
|---|---|---|
| Languages | `lib/l10n/*.arb`, `features/localization/` | English + Hindi. Chosen in Settings (or on the login screen), stored on the device and on the account (`PATCH /users/me/profile`). **To add a language:** copy `app_en.arb` to `app_<code>.arb`, translate, run `flutter gen-l10n`, add one line to `supported_languages.dart`. A test fails if keys or placeholders differ. The Hindi text was written without a native review: have a native speaker check it |
| Refer & invite | `features/referral/` | Code, copy, system share sheet, optional link, apply a friend's code, history. All rules (no self-referral, one code per account) are enforced by the backend; the app only shows the result. The backend has no referral status or reward model, so history shows "Joined" only |
| Subscriptions | `features/subscription/` | Plans from `GET /subscription-plans`; store prices from Google Play / StoreKit (`in_app_purchase`). A purchase is sent to `POST /subscriptions/verify-purchase`; only after the backend (which asks the store) accepts it is the purchase acknowledged and the status re-read. Restore, history, expiry and "manage in the store" guidance included. Nothing is activated by the client |
| Push notifications | `features/notifications/` | Firebase Cloud Messaging. Permission is only requested when the user taps *Turn on notifications*. Token registered with `POST /devices`, updated on refresh, removed on logout. Foreground banner, tap opens the inbox, inbox with unread count and mark-as-read |
| Google Ads | `features/ads/` | `google_mobile_ads` with UMP consent. Banner on Home and Settings; interstitial only after leaving the camera and paced (default: 3 saved photos and 3 minutes apart). Never on the camera screen or during capture. **Development and staging always use Google's public test ad units** |
| Help, About, Terms, Privacy | `features/support/`, `features/legal/` | Contact details and URLs come from configuration. No mail app / browser is handled with a message |

## Customer Settings (`features/settings/`, `features/profile/`)

Settings is a hub (`/settings`); every row opens a screen of its own. Customer settings are separate
from the admin panel's settings (`user_preferences` vs `admin_preferences`, `profile-photos` vs `admin-avatars`).

| Area | Behaviour |
|---|---|
| My Profile | View/edit name, optional phone number and date of birth (`PATCH /users/me/profile`); email is shown and changed under Account security |
| Profile photo | Gallery or camera, cropped square 512 px, re-encoded to JPEG (drops EXIF/location); uploaded through a backend-issued signed URL; remove supported |
| Account security | Change password (current password re-checked, then Supabase Auth `updateUser`); change email (password re-check, then a confirmation link; the address only changes after confirmation) |
| Appearance | Light / Dark / System. Stored on the device (applied before the first frame, so no flash) and mirrored to the account (`PUT`/`PATCH /users/me/preferences`); the account value is applied after sign-in on a new device |
| Language | Existing language picker (English, Hindi) |
| Notifications | Push on/off stored on the account and enforced by the backend (messages still appear in the inbox); device permission status and inbox shortcut |
| Privacy | What data is kept, Privacy Policy, ad choices (only where the consent form says one is required), delete account (password + confirmation; see `docs/DATABASE.md` for what is removed) |
| Help & Support / About | Support email and contact info; version, Terms and Privacy Policy (URLs from configuration) |
| Logout | Existing secure logout (removes the device's push token, clears the session) |

Not included on purpose: a usage-analytics toggle (the app records no usage events) and notification
categories (notifications have none). New personal data (phone number, date of birth, photo) must be
declared in the Play Data safety form and App Privacy questionnaire.

Tested: unit/widget tests plus an integration run against the real backend and database
(`test/integration/run_against_local_backend.py`, with stand-ins for Supabase Auth and Storage).
Not verified: real Supabase Auth behaviour for password/email change, real Storage uploads, gallery/camera
on a physical device, iOS, and the look of the dark theme on a screen.

### Step 7: required external setup

Nothing below is available in this repository; each item is needed before that feature can work for real.

- **Subscriptions:** a Google Play Console app with subscription products and an Apple App Store Connect
  app with auto-renewable subscriptions. Put each product id in the plan (`android_product_id` /
  `ios_product_id`, via the admin API). Backend credentials: see `backend/README.md`. Test with Play
  licence testers / App Store sandbox accounts, on a **real device or a Play-enabled emulator**.
- **Push:** a Firebase project with the Android app (package name) and iOS app (bundle id) registered; put
  the four `FIREBASE_*` values in `.env`. iOS also needs an **APNs authentication key uploaded to Firebase**
  and the **Push Notifications capability** (and Background Modes > Remote notifications) enabled for the
  Runner target in Xcode: that cannot be done from the command line here. The backend needs
  `PUSH_PROVIDER=fcm` and a Firebase service account. The app does not use `google-services.json` /
  `GoogleService-Info.plist`; it initialises Firebase from the `FIREBASE_*` values.
- **Release signing (Android):** create `android/key.properties` (git-ignored) with `storePassword`,
  `keyPassword`, `keyAlias`, `storeFile` to sign release builds. Without it, `flutter build appbundle --release`
  produces an **unsigned** bundle on purpose (it cannot be uploaded to Google Play). The `applicationId` is
  `com.newlooks.hairbeard` (it cannot be changed after the first Play upload). Full steps:
  [`../docs/DEPLOYMENT.md`](../docs/DEPLOYMENT.md).
- **Ads:** an AdMob account with an Android and an iOS app, banner and interstitial units. Native app ids:
  Android Gradle property `ADMOB_APP_ID` (**required for release builds**; debug uses Google's test app id).
  `flutter build` does not forward `-P`, so set the env var `ORG_GRADLE_PROJECT_ADMOB_APP_ID=ca-app-pub-...~...`
  or put `ADMOB_APP_ID=...` in `~/.gradle/gradle.properties`; iOS `ADMOB_APP_ID` in `ios/Flutter/Release.xcconfig`. Unit ids go in `.env`
  (`APP_ENV=prod` only). Create the consent (UMP) message in AdMob > Privacy & messaging. Review the
  `SKAdNetworkItems` list in `Info.plist` against Google's current list before shipping.
- **Legal and support:** the approved Terms and Privacy URLs, the support email/URL, website and Instagram URL.
- **Store policies:** declare the ad ID / data usage in the Play Data safety form and App Privacy
  questionnaire, and add an in-app privacy policy link (the Privacy Policy screen) to both store listings.

### Step 7: known limits

- Not verified on a real device or store: purchases, push delivery, ad rendering and the consent form.
  iOS was not built or run at all.
- `firebase_messaging` 17 marks `getToken`/`onTokenRefresh` deprecated in favour of `register()`/
  `onRegistered` (a Firebase Installation ID for a different send mode). The backend sends with the classic
  FCM token, so the deprecated calls are used deliberately (see `push_service.dart`); re-check on upgrade.
- No store server notifications (RTDN / App Store Server Notifications) yet: renewals and cancellations
  show up when the app next verifies or restores a purchase.
- Subscribers still see ads (no entitlement rule was requested).

## Authentication flow

Supabase Auth is the only identity system; the app never stores passwords. Sessions are
persisted and refreshed by the Supabase SDK.

1. **Sign up:** `signUp(email, password, data: {full_name})` against Supabase. If email
   confirmation is required there is no session, so the app shows *Verify your email*
   (resend with a 60 s cooldown, or go to login). If confirmation is off, the session is
   used immediately. The profile row comes from the database trigger.
2. **Log in:** Supabase verifies credentials -> the app calls `GET /users/me/profile` with
   the access token. That call proves FastAPI accepts the token and the account is active;
   only then does the router open Home. Rejections (disabled account, missing profile) sign
   the user out and show the server's message. An unverified email shows guidance and a
   resend shortcut.
3. **Session persistence:** on launch the stored session is restored and re-verified with the
   same API call. If the server is unreachable the user sees Retry / Log out (never a blank
   screen) and the session is kept.
4. **Token refresh:** the SDK refreshes automatically; additionally the API client refreshes
   once and retries on a 401. If the session cannot be recovered the user is signed out and sent
   to login with "Your session has expired".
5. **Log out:** terminates the Supabase session (local session is cleared even offline),
   drops profile data from memory, and returns to login.

### Continue with Google

Login and Sign up have a **Continue with Google** button. It uses Supabase's browser OAuth:
the app opens Google in the browser, Google returns to the app through the deep link
`newlooks://login-callback` (registered in `AndroidManifest.xml` and `ios/Runner/Info.plist`),
the Supabase SDK turns it into a session, and the app then loads the profile like after a
normal login. A first-time Google user gets an account (and the profile row, by the same
database trigger) automatically. It only works once this one-time setup is done:

1. Google Cloud Console -> *APIs & Services -> Credentials* -> create an **OAuth client ID** of
   type **Web application**. Add the authorized redirect URI shown in Supabase under
   *Authentication -> Providers -> Google* (`https://<project>.supabase.co/auth/v1/callback`).
2. Supabase dashboard -> *Authentication -> Providers -> Google*: enable it and paste that
   client ID and secret.
3. Supabase dashboard -> *Authentication -> URL Configuration -> Redirect URLs*: add
   `newlooks://login-callback`.

Without step 2 the browser shows a "provider is not enabled" error and nobody is signed in.

Route protection (`lib/routing/app_router.dart`, `authRedirect`): signed-out users can only
reach login / sign-up / verify-email; signed-in users are bounced off those to Home.

## Layout (`lib/`)

| Folder | Purpose |
|---|---|
| `config/` | `AppConfig`: environment values from `--dart-define` |
| `constants/` | App and API constants |
| `core/errors` | `AppException`, the single error type (mirrors the backend envelope) |
| `core/network` | `ApiClient` (Dio): base URL, bearer token, refresh-on-401, timeouts, error mapping |
| `core/providers` | Riverpod providers wiring config, auth repository, API client |
| `theme/` | Material 3 theme; `app_branding.dart` is the single place to set colours / logo |
| `routing/` | go_router table and auth redirect rules |
| `shared/widgets/` | Reusable buttons, text fields, messages, empty/error/loading views |
| `models/` | `UserProfile` (matches backend `ProfileOut`) |
| `features/auth` | `data/` Supabase repository, `application/` controller + state, `presentation/` screens |
| `features/profile`, `features/settings`, `features/home` | Feature screens (+ `profile/data` API repository) |
| `features/localization`, `referral`, `subscription`, `notifications`, `ads`, `support`, `legal` | Step 7 features (`data/` + `application/` + `presentation/`) |
| `l10n/` | ARB translation files; generated code in `l10n/generated/` (run `flutter gen-l10n` after editing) |
| `core/l10n`, `core/services` | `context.l10n`, link launching and sharing behind interfaces |
| `app_session_services.dart` | Starts push, purchase listening, ads and language sync for the signed-in session |
| `utils/` | Validators, logger |

State management: Riverpod (`Notifier`). Dependency direction: screens -> controller ->
repositories -> Supabase SDK / `ApiClient`.

## Security notes

- Only the public client key is in the app; no service-role key, no database URL.
- `.env` files are git-ignored; `.env.example` holds placeholders.
- The app never sends `role` or other protected fields; the backend rejects them anyway (422).
- Tokens and passwords are never logged.
