#!/usr/bin/env python3
"""Runs the admin panel's real service layer against the REAL FastAPI backend.

Starts a throwaway PostgreSQL (Supabase shim + every migration), local stand-ins
for Supabase Auth and Supabase Storage (NOT Supabase; no project, credentials or
network are involved), the real backend with a test JWT secret, then runs
`node --test test/integration` and cleans everything up.

Usage (from admin/):  npm run test:integration
Needs: PostgreSQL 16 binaries (brew install postgresql@16) and backend/.venv.
"""

import glob
import json
import os
import shutil
import socket
import subprocess
import sys
import tempfile
import threading
import time
import urllib.request
from pathlib import Path

import psycopg

HERE = Path(__file__).resolve().parent
ADMIN = HERE.parents[1]
ROOT = ADMIN.parent
BACKEND = ROOT / "backend"
sys.path.insert(0, str(ROOT / "mobile/test/integration"))  # reuse the GoTrue stand-in
sys.path.insert(0, str(HERE))

from fake_storage import FakeStorage  # noqa: E402
from fake_supabase_auth import FakeSupabaseAuth  # noqa: E402

SECRET = "e2e-test-secret-which-is-long-enough-32b"
PASSWORD = "Correct-Horse-9"


def free_port() -> int:
    with socket.socket() as s:
        s.bind(("127.0.0.1", 0))
        return s.getsockname()[1]


def pg_bin() -> str:
    found = shutil.which("initdb")
    if found:
        return str(Path(found).parent)
    for pattern in ("/opt/homebrew/opt/postgresql@*/bin", "/usr/local/opt/postgresql@*/bin"):
        for c in sorted(glob.glob(pattern), reverse=True):
            if (Path(c) / "initdb").exists():
                return c
    sys.exit("PostgreSQL binaries not found: brew install postgresql@16")


def http_get(url: str) -> None:
    urllib.request.urlopen(url, timeout=3).read()


def post_json(url: str, body: dict) -> None:
    req = urllib.request.Request(url, json.dumps(body).encode(), {"Content-Type": "application/json"})
    urllib.request.urlopen(req, timeout=5).read()


def main() -> int:
    bindir = pg_bin()
    base = Path(tempfile.mkdtemp(prefix="sfadmin"))
    data, sock, pg_port = base / "data", base / "s", free_port()
    sock.mkdir()
    server = None
    try:
        subprocess.run([f"{bindir}/initdb", "-D", str(data), "-U", "postgres", "--auth=trust"], check=True, capture_output=True)
        subprocess.run([f"{bindir}/pg_ctl", "-D", str(data), "-w", "-l", str(base / "pg.log"),
                        "-o", f"-p {pg_port} -k {sock} -c listen_addresses=''", "start"], check=True, capture_output=True)
        with psycopg.connect(f"host={sock} port={pg_port} user=postgres dbname=postgres", autocommit=True) as c:
            c.execute("create database e2e")
        dsn = f"host={sock} port={pg_port} user=postgres dbname=e2e"
        with psycopg.connect(dsn, autocommit=True) as c:
            c.execute((ROOT / "supabase/tests/support/00_supabase_shim.sql").read_text())
            for m in sorted((ROOT / "supabase/migrations").glob("*.sql")):
                c.execute(m.read_text())

        storage_port, auth_port, api_port = free_port(), free_port(), free_port()
        # The backend talks to "Supabase" at storage_port; its JWT issuer is derived from that URL.
        supabase_url = f"http://127.0.0.1:{storage_port}"
        storage = FakeStorage(storage_port)
        auth = FakeSupabaseAuth(dsn, SECRET, f"{supabase_url}/auth/v1", auth_port)
        for srv in (storage.server, auth.server):
            threading.Thread(target=srv.serve_forever, daemon=True).start()
        auth_url = f"http://127.0.0.1:{auth_port}"

        # Accounts are created through the (fake) Auth API, so the real handle_new_user() trigger makes the profiles.
        accounts = {"admin@e2e.test": "Ada Admin", "customer@e2e.test": "Casey Customer", "other@e2e.test": "Olly Other"}
        for email, name in accounts.items():
            post_json(f"{auth_url}/auth/v1/signup", {"email": email, "password": PASSWORD, "data": {"full_name": name}})
            http_get(f"{auth_url}/_confirm?email={email}")
        with psycopg.connect(dsn, autocommit=True) as c:
            c.execute("update public.profiles set role = 'admin' where id = (select id from auth.users where email = 'admin@e2e.test')")
            plan = c.execute("insert into public.subscription_plans (name, price_amount, currency_code, duration_days) values ('Seed Store Plan', 99, 'INR', 30) returning id").fetchone()[0]
            store_sub = c.execute(
                """insert into public.user_subscriptions (user_id, plan_id, status, starts_at, expires_at, platform, store_transaction_id)
                   values ((select id from auth.users where email = 'other@e2e.test'), %s, 'active', now() - interval '1 day', now() + interval '29 days', 'android', 'GPA.e2e-1') returning id""",
                [plan]).fetchone()[0]

        env = {**os.environ, "SUPABASE_URL": supabase_url, "SUPABASE_JWT_SECRET": SECRET, "SUPABASE_DB_URL": dsn,
               "SUPABASE_SERVICE_ROLE_KEY": "test-only-service-role-key", "APP_ENV": "dev", "CORS_ORIGINS": "http://localhost:5173"}
        env.pop("PUSH_PROVIDER", None)
        server = subprocess.Popen(
            [str(BACKEND / ".venv/bin/python"), "-m", "uvicorn", "app.main:app", "--port", str(api_port), "--log-level", "warning"],
            cwd=BACKEND, env=env,
        )
        api_url = f"http://127.0.0.1:{api_port}"
        for _ in range(60):
            try:
                http_get(f"{api_url}/health")
                break
            except Exception:
                time.sleep(0.5)
        else:
            print("backend did not start", file=sys.stderr)
            return 1

        node_env = {
            **os.environ,
            "E2E_API_BASE_URL": f"{api_url}/api/v1",
            "E2E_SUPABASE_URL": auth_url,
            "E2E_ANON_KEY": "test-anon-key",
            "E2E_STORAGE_URL": supabase_url,
            "E2E_PASSWORD": PASSWORD,
            "E2E_STORE_SUBSCRIPTION_ID": str(store_sub),
            "E2E_STORE_PLAN_ID": str(plan),
        }
        # Separate runs, in order: the second file starts from the state the first one leaves behind.
        codes = [
            subprocess.run(["node", "--test", "--test-concurrency=1", f"test/integration/{name}.integration.test.js"], cwd=ADMIN, env=node_env).returncode
            for name in ("admin_flow", "admin_enhancements", "admin_styles_revenue")
        ]
        return max(codes)
    finally:
        if server:
            server.terminate()
        subprocess.run([f"{bindir}/pg_ctl", "-D", str(data), "-m", "immediate", "stop"], capture_output=True)
        shutil.rmtree(base, ignore_errors=True)


if __name__ == "__main__":
    sys.exit(main())
