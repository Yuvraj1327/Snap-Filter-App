# Admin: Revenue, Hairstyles, Beards & Moustaches

Three sections of the admin panel, all served by the existing FastAPI backend and Supabase database. Everything is behind
`require_admin` (a verified, active `profiles.role = 'admin'`), enforced once on the `/admin` router.

## 1. Hairstyles (`/hairstyles`) and Beards & Moustaches (`/beard-styles`)

Both are **views over the one `filters` table** (`kind = 'hair'` / `kind = 'beard'`). Nothing is copied, so a record cannot exist twice,
and Filter Management shows the same records. The existing 2D picture, 3D model, preview-photo, publish and delete workflows are
unchanged; these sections add counts, kind-scoped lists and guards on top of them.

| Endpoint (`/api/v1/admin/...`) | Purpose |
|---|---|
| `GET {hairstyles,beard-styles}/summary` | Counts from the database: total, published (`is_active`), draft, published-but-hidden (category disabled), by type (3D / 2D / Lens), models needing attention, models without a realistic photo, filters with no type. Beards add `by_style` (beard / moustache). |
| `GET {...}` | Paged list; filters `q`, `status` (published/draft), `provider`, and `style` (beards). |
| `POST {...}/upload-3d` | Raw `.glb` body -> the existing automatic 3D pipeline -> a **draft**. Beards take `style=beard|moustache`. |
| `PATCH {...}/{id}` | Name, description, sort order (and `style` for beards). |
| `POST {...}/{id}/publish` / `unpublish` | The existing publish rules still apply (analysis must be `ok`, files present). |
| `DELETE {...}/{id}?confirm_name=<exact name>` | Removes the record and its stored files; refused (422 `confirmation_mismatch`) unless the exact name is sent. |
| `PUT /admin/filters/{id}/preview-image` (existing) | The realistic human portrait (thumbnail + preview only; the model is untouched). |

* **Duplicate prevention:** an upload or rename is refused with 409 `duplicate_style` (same name within the kind, case/space-insensitive) or
  `duplicate_model` (the same GLB bytes, by SHA-256). Checked while holding a per-kind advisory lock, so two simultaneous uploads cannot both pass.
* **Filters with no type:** filters that were added by hand have `kind = null`, so they belong to neither section. Each section's summary
  therefore also reports `app_filters` (every filter in the app: total, hair, beard, no type, published/draft, 3D/2D/Lens), and
  `GET {...}/unclassified` lists the type-less filters. `POST {...}/unclassified/{id}/classify` gives one its type (beards: optional
  `style`). It only sets the type (and never changes a filter that already has one); files, category and publish state are untouched, and a
  name that already exists in the section is refused (409).
* **Looks built into the Flutter app:** the app also ships its own filters (2D pictures and 3D models in the app bundle), which are not database
  records. `GET /admin/bundled-filters` reports them (names, hair/beard, 2D and/or 3D; distinct looks are never double counted) from
  `backend/app/data/bundled_filters.json`, which `backend/scripts/sync_bundled_filters.py` generates from the app's own Dart files.
  A test fails when the JSON and the Dart source disagree, so after adding or removing a bundled filter run the script. The admin pages add
  these to the catalogue counts (the "All filters in the app" strip) and list them read-only; editing one needs a new app release.
* **Scope:** an id of one kind sent to the other section is a 404.
* **Moustache:** there was no stored beard/moustache distinction. Migration `20261223100000_beard_style.sql` (additive: one nullable column and
  a check) adds `filters.beard_style`. When it is null, a 2D filter keeps its automatically detected `placement.style`; everything else is a beard.
  Rollback: `supabase/rollback/20261223100000_beard_style_down.sql`. **Review with `--dry-run` before applying to a live project.**
* **Published vs live:** "published" is `is_active`; a customer only sees it while its category is active too. The panel flags the difference.

## 2. Revenue (`/revenue`)

**The system records no payment amounts.** There is no payments table; a subscription row has a plan, a store transaction id and a validity window.
Revenue is therefore *derived*, and every response says so (`amount_basis = "plan_reference_price"`):

* a revenue event is a `user_subscriptions` row created from a store purchase that Google Play / the App Store confirmed (`platform is not null`);
* its amount is the plan's `price_amount` (the table itself calls it a reference price) in the plan's currency; dated by `created_at` (first verified), UTC;
* **manual admin grants are never revenue**; currencies are **never added together**; an empty system returns empty lists and zeros.

| Endpoint | Purpose |
|---|---|
| `GET /admin/revenue/monetization` | Which stores are configured, plan/product linkage, counts, and the list of **missing integrations**. |
| `GET /admin/revenue/overview?date_from&date_to` | All-time / this month / this year / selected range totals; daily series; last 12 months; yearly; breakdown by store and plan; manual grants in range. |
| `GET /admin/revenue/transactions` | Paged store purchases with date range, store, plan and search (email / store transaction id). The panel exports the listed rows as CSV (formula-injection safe, capped at 5,000 rows). |

### Required backend integration for exact revenue (not implemented)

1. Configure Google Play and/or App Store Server API credentials (see `backend/.env.example`), and link plans to store product ids. Until then no purchase is verified.
2. A **payment ledger**: a `payment_transactions` table storing the paid amount, currency, tax, store fee, renewal and refund per payment, filled from Google Play
   Real-time Developer Notifications and App Store Server Notifications. Today a renewal updates the same subscription row in place and refunds are not seen, so
   the figures overstate refunds and understate renewals. The Revenue page states this.

## Tests

* Backend: `tests/test_admin_styles.py`, `tests/test_admin_revenue.py` (real PostgreSQL; counts, duplicates, scope, access, delete confirmation, migration rollback, currency separation, ranges).
* Admin: `src/utils/styles.test.js`, `src/utils/revenue.test.js`, render tests, and `test/integration/admin_styles_revenue.integration.test.js` (the real services against the real backend).
