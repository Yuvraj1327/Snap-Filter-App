#!/usr/bin/env bash
# Verifies migration 20261220100000_filter_placement and its rollback WITHOUT touching production.
#
#   ./supabase/tests/staging_migration_check.sh                  # default: throwaway local PostgreSQL
#   STAGING_DB_URL='postgresql://...' I_CONFIRM_THIS_IS_STAGING='<db host>' \
#       ./supabase/tests/staging_migration_check.sh --staging    # a real STAGING database
#
# Local mode builds every earlier migration, seeds representative existing data, applies the new migration,
# checks that nothing existing changed and that the new constraints work, rolls back, and re-applies.
#
# Staging mode (never run automatically): refuses unless STAGING_DB_URL is given explicitly AND
# I_CONFIRM_THIS_IS_STAGING equals that URL's host; it never reads backend/.env or any other config, so it
# cannot reach the production database by accident. It applies the migration only to the database you name,
# checks it, and leaves it applied (the rollback script is printed). It does NOT seed or delete any data.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
SUPA="$ROOT/supabase"
MIG="$SUPA/migrations/20261220100000_filter_placement.sql"
DOWN="$SUPA/rollback/20261220100000_filter_placement_down.sql"

if ! command -v psql >/dev/null 2>&1; then
  for d in /opt/homebrew/opt/postgresql@*/bin /usr/local/opt/postgresql@*/bin /usr/lib/postgresql/*/bin; do
    [ -x "$d/psql" ] && PATH="$d:$PATH" && break
  done
fi
command -v psql >/dev/null 2>&1 || { echo "psql not found." >&2; exit 1; }

q() { psql "$1" -v ON_ERROR_STOP=1 -q -t -A -c "$2"; }
has_col() { [ "$(q "$1" "select count(*) from information_schema.columns where table_schema='public' and table_name='filters' and column_name='$2'")" = "1" ]; }
expect_fail() { # url sql what
  if psql "$1" -v ON_ERROR_STOP=1 -q -c "$2" >/dev/null 2>&1; then echo "FAIL: $3 was accepted" >&2; exit 1; fi
  echo "    ok - rejected: $3"
}

checks_after_up() {
  local url="$1"
  for c in original_path kind placement asset_meta; do has_col "$url" "$c" || { echo "FAIL: column $c missing" >&2; exit 1; }; done
  echo "    ok - 4 new columns present"
  psql "$url" -v ON_ERROR_STOP=1 -q -f "$SUPA/tests/verify_schema.sql" >/dev/null 2>&1
  echo "    ok - verify_schema.sql (RLS still on, anon has no access)"
  [ "$(q "$url" "select count(*) from storage.buckets where id='filter-originals' and not public and file_size_limit=8388608")" = "1" ] || { echo "FAIL: filter-originals bucket" >&2; exit 1; }
  [ "$(q "$url" "select count(*) from pg_policies where schemaname='storage' and tablename='objects' and policyname like 'filter originals:%' and cmd in ('SELECT','INSERT')")" = "2" ] || { echo "FAIL: originals policies" >&2; exit 1; }
  [ "$(q "$url" "select count(*) from pg_policies where schemaname='storage' and tablename='objects' and (qual like '%filter-originals%' or with_check like '%filter-originals%') and cmd in ('UPDATE','DELETE','ALL')")" = "0" ] || { echo "FAIL: originals must have no update/delete policy" >&2; exit 1; }
  [ "$(q "$url" "select count(*) from pg_policies where schemaname='storage' and tablename='objects' and (qual like '%filter-originals%' or with_check like '%filter-originals%') and not (qual like '%is_admin%' or with_check like '%is_admin%')")" = "0" ] || { echo "FAIL: originals policies must be admin-only" >&2; exit 1; }
  echo "    ok - filter-originals bucket is private, 8 MiB, admin read/insert only, no update/delete policy"
}

if [ "${1:-}" = "--staging" ]; then
  URL="${STAGING_DB_URL:-}"
  [ -n "$URL" ] || { echo "Set STAGING_DB_URL explicitly." >&2; exit 2; }
  HOST="$(python3 -c 'import sys; from urllib.parse import urlparse, parse_qs; u = urlparse(sys.argv[1]); print(u.hostname or parse_qs(u.query).get("host", [""])[0])' "$URL")"
  [ "${I_CONFIRM_THIS_IS_STAGING:-}" = "$HOST" ] || {
    echo "Refusing: set I_CONFIRM_THIS_IS_STAGING=$HOST to confirm this database is STAGING (not production)." >&2; exit 2; }
  echo "==> STAGING database host: $HOST"
  if has_col "$URL" original_path; then echo "Migration already applied here; nothing to do."; exit 0; fi
  echo "==> Applying migration (single transaction)"
  psql "$URL" -v ON_ERROR_STOP=1 -q --single-transaction -f "$MIG"
  checks_after_up "$URL"
  echo "==> OK on staging. Rollback if needed: psql \"\$STAGING_DB_URL\" -f $DOWN"
  exit 0
fi

# ---------------------------------------------------------------- local throwaway cluster
WORK="$(mktemp -d)"; DATA="$WORK/data"; SOCK="$WORK/sock"; mkdir -p "$SOCK"; PORT=54398
cleanup() { pg_ctl -D "$DATA" -m immediate stop >/dev/null 2>&1 || true; rm -rf "$WORK"; }
trap cleanup EXIT
initdb -D "$DATA" -U postgres --auth=trust --encoding=UTF8 >/dev/null
pg_ctl -D "$DATA" -w -l "$WORK/pg.log" -o "-p $PORT -k $SOCK -c listen_addresses=''" start >/dev/null
createdb -h "$SOCK" -p "$PORT" -U postgres staging_replica
URL="postgresql://postgres@/staging_replica?host=$SOCK&port=$PORT"

echo "==> Staging replica: shim + every migration BEFORE this one"
psql "$URL" -v ON_ERROR_STOP=1 -q -f "$SUPA/tests/support/00_supabase_shim.sql"
for f in $(ls "$SUPA"/migrations/*.sql | sort); do
  [ "$f" = "$MIG" ] && continue
  case "$(basename "$f")" in 20261220*) continue ;; esac
  psql "$URL" -v ON_ERROR_STOP=1 -q -f "$f"
done
has_col "$URL" original_path && { echo "FAIL: columns exist before the migration" >&2; exit 1; }

echo "==> Seeding existing catalogue data (what production looks like before)"
psql "$URL" -v ON_ERROR_STOP=1 -q <<'SQL'
insert into public.filter_categories (id, name) values ('00000000-0000-0000-0000-0000000000c1', 'Hairstyles');
insert into public.filters (id, category_id, name, asset_path, thumbnail_path, preview_path, is_active, is_featured, featured_order, featured_at)
values ('00000000-0000-0000-0000-0000000000f1', '00000000-0000-0000-0000-0000000000c1', 'Existing Filter',
        '00000000-0000-0000-0000-0000000000f1/asset-a.bin', '00000000-0000-0000-0000-0000000000f1/thumbnail-t.png',
        '00000000-0000-0000-0000-0000000000f1/preview-p.png', true, true, 1, now()),
       ('00000000-0000-0000-0000-0000000000f2', '00000000-0000-0000-0000-0000000000c1', 'Draft Filter', null, null, null, false, false, 0, null);
SQL
BEFORE="$(q "$URL" "select md5(string_agg(f::text, '|' order by id)) from public.filters f")"
COUNT="$(q "$URL" "select count(*) from public.filters")"

echo "==> Applying the migration"
psql "$URL" -v ON_ERROR_STOP=1 -q --single-transaction -f "$MIG"
checks_after_up "$URL"
AFTER="$(q "$URL" "select md5(string_agg((f.id, f.category_id, f.name, f.description, f.asset_path, f.thumbnail_path, f.preview_path, f.sort_order, f.is_active, f.is_featured, f.featured_order, f.featured_at, f.created_at, f.updated_at)::text, '|' order by f.id)) from public.filters f")"
BEFORE_COLS="$(q "$URL" "select md5(string_agg((f.id, f.category_id, f.name, f.description, f.asset_path, f.thumbnail_path, f.preview_path, f.sort_order, f.is_active, f.is_featured, f.featured_order, f.featured_at, f.created_at, f.updated_at)::text, '|' order by f.id)) from public.filters f")"
[ "$AFTER" = "$BEFORE_COLS" ] && [ "$(q "$URL" "select count(*) from public.filters")" = "$COUNT" ] || { echo "FAIL: existing rows changed" >&2; exit 1; }
[ "$(q "$URL" "select count(*) from public.filters where original_path is not null or kind is not null or placement is not null or asset_meta is not null")" = "0" ] || { echo "FAIL: new columns not null for old rows" >&2; exit 1; }
echo "    ok - $COUNT existing rows intact, new columns null"

echo "==> Constraints"
F=00000000-0000-0000-0000-0000000000f1
expect_fail "$URL" "update public.filters set kind='hat' where id='$F'" "kind outside hair/beard"
expect_fail "$URL" "update public.filters set placement='[1]'::jsonb where id='$F'" "placement that is not an object"
expect_fail "$URL" "update public.filters set asset_meta='\"x\"'::jsonb where id='$F'" "asset_meta that is not an object"
expect_fail "$URL" "update public.filters set original_path='other-id/original-x.png' where id='$F'" "original_path under another filter's folder"
expect_fail "$URL" "update public.filters set original_path=asset_path where id='$F'" "original_path equal to the optimised asset"
q "$URL" "update public.filters set original_path='$F/original-ok.png', kind='hair', placement='{\"v\":2}'::jsonb, asset_meta='{}'::jsonb where id='$F'" >/dev/null
echo "    ok - valid values accepted"

echo "==> Existing RLS tests still pass with the new migration (clean database: they insert their own data)"
createdb -h "$SOCK" -p "$PORT" -U postgres rls_check
RLS_URL="postgresql://postgres@/rls_check?host=$SOCK&port=$PORT"
psql "$RLS_URL" -v ON_ERROR_STOP=1 -q -f "$SUPA/tests/support/00_supabase_shim.sql"
for f in $(ls "$SUPA"/migrations/*.sql | sort); do psql "$RLS_URL" -v ON_ERROR_STOP=1 -q -f "$f"; done
psql "$RLS_URL" -v ON_ERROR_STOP=1 -q -f "$SUPA/tests/rls_tests.sql" >/dev/null 2>"$WORK/rls.err" || { cat "$WORK/rls.err" >&2; echo "FAIL: rls_tests.sql" >&2; exit 1; }
echo "    ok - rls_tests.sql"
psql "$RLS_URL" -v ON_ERROR_STOP=1 -q -f "$SUPA/tests/rls_filter_originals.sql" >/dev/null 2>"$WORK/rls2.err" || { cat "$WORK/rls2.err" >&2; echo "FAIL: rls_filter_originals.sql" >&2; exit 1; }
echo "    ok - rls_filter_originals.sql (originals are admin-only and immutable from clients)"

echo "==> Rollback"
psql "$URL" -v ON_ERROR_STOP=1 -q -f "$DOWN"
for c in original_path kind placement asset_meta; do has_col "$URL" "$c" && { echo "FAIL: $c still present" >&2; exit 1; }; done
[ "$(q "$URL" "select count(*) from public.filters")" = "$COUNT" ] || { echo "FAIL: rollback lost rows" >&2; exit 1; }
[ "$(q "$URL" "select asset_path from public.filters where id='$F'")" = "$F/asset-a.bin" ] || { echo "FAIL: rollback changed old data" >&2; exit 1; }
[ "$(q "$URL" "select count(*) from storage.buckets where id='filter-originals'")" = "0" ] || { echo "FAIL: empty originals bucket not removed" >&2; exit 1; }
echo "    ok - columns and the (empty) originals bucket removed; $COUNT rows and old values intact"

echo "==> Re-apply after rollback"
psql "$URL" -v ON_ERROR_STOP=1 -q --single-transaction -f "$MIG"
checks_after_up "$URL"

echo "==> Staging-mode guard (must refuse without confirmation)"
if STAGING_DB_URL="$URL" "${BASH_SOURCE[0]}" --staging >/dev/null 2>&1; then echo "FAIL: staging mode ran without confirmation" >&2; exit 1; fi
echo "    ok - refused without I_CONFIRM_THIS_IS_STAGING"
echo
echo "==> MIGRATION CHECKS PASSED (local staging replica; a real staging database has NOT been touched)"
