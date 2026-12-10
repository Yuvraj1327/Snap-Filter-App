#!/usr/bin/env bash
# Applies every migration to a THROWAWAY local PostgreSQL (no Docker, no Supabase
# project, no network) and runs the structural + RLS tests.
#
#   ./supabase/tests/run_local.sh
#
# Requires PostgreSQL 15+ binaries (initdb, pg_ctl, psql). On macOS:
#   brew install postgresql@16
# The temporary cluster lives in a temp dir and is deleted on exit.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
SUPA="$ROOT/supabase"

# Locate PostgreSQL binaries.
if ! command -v initdb >/dev/null 2>&1; then
  for d in /opt/homebrew/opt/postgresql@*/bin /usr/local/opt/postgresql@*/bin /usr/lib/postgresql/*/bin; do
    [ -x "$d/initdb" ] && PATH="$d:$PATH" && break
  done
fi
command -v initdb >/dev/null 2>&1 || { echo "PostgreSQL binaries not found (initdb)." >&2; exit 1; }

WORK="$(mktemp -d)"
DATA="$WORK/data"
SOCK="$WORK/sock"
mkdir -p "$SOCK"
PGPORT_LOCAL=54399

cleanup() {
  pg_ctl -D "$DATA" -m immediate stop >/dev/null 2>&1 || true
  rm -rf "$WORK"
}
trap cleanup EXIT

initdb -D "$DATA" -U postgres --auth=trust --encoding=UTF8 >/dev/null
pg_ctl -D "$DATA" -w -l "$WORK/pg.log" \
  -o "-p $PGPORT_LOCAL -k $SOCK -c listen_addresses=''" start >/dev/null

PSQL=(psql -h "$SOCK" -p "$PGPORT_LOCAL" -U postgres -v ON_ERROR_STOP=1 -q)
createdb -h "$SOCK" -p "$PGPORT_LOCAL" -U postgres snapfilter_test

run() { "${PSQL[@]}" -d snapfilter_test "$@"; }

echo "==> Supabase compatibility shim"
run -f "$SUPA/tests/support/00_supabase_shim.sql"

echo "==> Applying migrations"
for f in $(ls "$SUPA"/migrations/*.sql | sort); do
  echo "    $(basename "$f")"
  run -f "$f"
done

echo "==> Structural verification"
run -f "$SUPA/tests/verify_schema.sql" 2>&1 >/dev/null | sed -e 's/^psql:.*NOTICE:  //' -e 's/^NOTICE:  //'

echo "==> RLS tests"
"${PSQL[@]}" -d snapfilter_test -f "$SUPA/tests/rls_tests.sql" 2>&1 >/dev/null \
  | sed -e 's/^psql:.*NOTICE:  //' -e 's/^NOTICE:  //'

echo
echo "==> ALL CHECKS PASSED"
