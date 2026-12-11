#!/usr/bin/env python3
"""Runs the Flutter ApiClient against the REAL FastAPI backend.

Starts a throwaway PostgreSQL (Supabase shim + all migrations), creates test
users, starts uvicorn with a test JWT secret, mints tokens, runs
`flutter test test/integration`, then cleans up. No Supabase project, real
credentials or network are involved.

Usage (from mobile/):  ../backend/.venv/bin/python test/integration/run_against_local_backend.py
Needs: PostgreSQL 16 binaries (brew install postgresql@16).
"""

import glob
import os
import shutil
import socket
import subprocess
import sys
import tempfile
import threading
import time
import urllib.error
import urllib.request
import uuid
from datetime import datetime, timedelta, timezone
from pathlib import Path

import jwt
import psycopg

sys.path.insert(0, str(Path(__file__).resolve().parent))
sys.path.insert(0, str(Path(__file__).resolve().parents[3] / "admin/test/integration"))
from fake_storage import FakeStorage  # noqa: E402
from fake_supabase_auth import FakeSupabaseAuth  # noqa: E402
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer  # noqa: E402

ROOT = Path(__file__).resolve().parents[3]
BACKEND = ROOT / "backend"
MOBILE = ROOT / "mobile"
SECRET = "e2e-test-secret-which-is-long-enough-32b"
ACCOUNT_PASSWORD = "Correct-Horse-1"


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


def gateway(port: int, routes: dict[str, int]) -> ThreadingHTTPServer:
    """One "Supabase" host that forwards /auth/v1 and /storage/v1 to the two fakes."""

    class Handler(BaseHTTPRequestHandler):
        def log_message(self, *a):
            pass

        def _forward(self):
            target = next((p for prefix, p in routes.items() if self.path.startswith(prefix)), None)
            if target is None:
                self.send_response(404)
                self.send_header("Content-Length", "0")
                self.end_headers()
                return
            body = self.rfile.read(int(self.headers.get("Content-Length") or 0))
            req = urllib.request.Request(f"http://127.0.0.1:{target}{self.path}", data=body or None, method=self.command)
            for k, v in self.headers.items():
                if k.lower() not in ("host", "content-length", "connection"):
                    req.add_header(k, v)
            try:
                resp = urllib.request.urlopen(req, timeout=20)
            except urllib.error.HTTPError as e:
                resp = e
            data = resp.read()
            self.send_response(resp.status if hasattr(resp, "status") else resp.code)
            self.send_header("Content-Type", resp.headers.get("Content-Type", "application/json"))
            self.send_header("Content-Length", str(len(data)))
            self.end_headers()
            self.wfile.write(data)

        do_GET = do_POST = do_PUT = do_PATCH = do_DELETE = _forward

    return ThreadingHTTPServer(("127.0.0.1", port), Handler)


def post_json(url: str, body: dict) -> dict:
    import json

    req = urllib.request.Request(url, data=json.dumps(body).encode(), headers={"Content-Type": "application/json"})
    return json.loads(urllib.request.urlopen(req, timeout=10).read() or b"{}")


def token(sub: uuid.UUID, seconds: int, issuer: str) -> str:
    now = datetime.now(timezone.utc)
    return jwt.encode(
        {"sub": str(sub), "aud": "authenticated", "role": "authenticated",
         "iss": f"{issuer}/auth/v1", "iat": now - timedelta(hours=2), "exp": now + timedelta(seconds=seconds)},
        SECRET, algorithm="HS256",
    )


def main() -> int:
    bindir = pg_bin()
    base = Path(tempfile.mkdtemp(prefix="sfe2e"))
    data, sock, port = base / "data", base / "s", free_port()
    sock.mkdir()
    server = None
    try:
        subprocess.run([f"{bindir}/initdb", "-D", str(data), "-U", "postgres", "--auth=trust"], check=True, capture_output=True)
        subprocess.run([f"{bindir}/pg_ctl", "-D", str(data), "-w", "-l", str(base / "pg.log"),
                        "-o", f"-p {port} -k {sock} -c listen_addresses=''", "start"], check=True, capture_output=True)
        with psycopg.connect(f"host={sock} port={port} user=postgres dbname=postgres", autocommit=True) as c:
            c.execute("create database e2e")
        dsn = f"host={sock} port={port} user=postgres dbname=e2e"
        user, disabled, no_profile, admin_user = uuid.uuid4(), uuid.uuid4(), uuid.uuid4(), uuid.uuid4()
        with psycopg.connect(dsn, autocommit=True) as c:
            c.execute((ROOT / "supabase/tests/support/00_supabase_shim.sql").read_text())
            for m in sorted((ROOT / "supabase/migrations").glob("*.sql")):
                c.execute(m.read_text())
            # The handle_new_user() trigger creates the profile, as on signup.
            c.execute("insert into auth.users (id, email, raw_user_meta_data) values (%s, 'e2e@example.test', '{\"full_name\": \"E2E User\"}')", [user])
            c.execute("insert into auth.users (id, email) values (%s, 'off@example.test')", [disabled])
            c.execute("update public.profiles set is_active = false where id = %s", [disabled])

        # Fake Supabase Auth + Storage behind one host, like the real project URL. The backend uses it for
        # signed photo uploads and for account deletion (password re-check + admin delete).
        storage_port, auth_port, gateway_port, api_port = free_port(), free_port(), free_port(), free_port()
        supabase_url = f"http://127.0.0.1:{gateway_port}"
        storage = FakeStorage(storage_port)
        auth = FakeSupabaseAuth(dsn, SECRET, f"{supabase_url}/auth/v1", auth_port)
        gw = gateway(gateway_port, {"/auth/v1": auth_port, "/storage/v1": storage_port})
        for srv in (storage.server, auth.server, gw):
            threading.Thread(target=srv.serve_forever, daemon=True).start()
        # Accounts that exist in the fake Auth (needed for the password re-check) are created via its API.
        deletable_email = "delete-me@example.test"
        post_json(f"http://127.0.0.1:{auth_port}/auth/v1/signup",
                  {"email": deletable_email, "password": ACCOUNT_PASSWORD, "data": {"full_name": "Delete Me"}})
        urllib.request.urlopen(f"http://127.0.0.1:{auth_port}/_confirm?email={deletable_email}", timeout=5)
        deletable = post_json(f"http://127.0.0.1:{auth_port}/auth/v1/token?grant_type=password",
                              {"email": deletable_email, "password": ACCOUNT_PASSWORD})
        # The shared e2e user must also be known to the fake Auth so its password can be checked.
        auth.users["e2e@example.test"] = {"id": str(user), "password": ACCOUNT_PASSWORD, "confirmed": True, "meta": {}}
        with psycopg.connect(dsn, autocommit=True) as c:
            c.execute("insert into auth.users (id, email) values (%s, 'admin-e2e@example.test')", [admin_user])
            c.execute("update public.profiles set role = 'admin' where id = %s", [admin_user])

        env = {**os.environ, "SUPABASE_URL": supabase_url, "SUPABASE_JWT_SECRET": SECRET, "SUPABASE_DB_URL": dsn,
               "SUPABASE_ANON_KEY": "test-anon-key", "SUPABASE_SERVICE_ROLE_KEY": "test-only-service-role-key", "APP_ENV": "dev"}
        env.pop("PUSH_PROVIDER", None)
        server = subprocess.Popen(
            [str(BACKEND / ".venv/bin/python"), "-m", "uvicorn", "app.main:app", "--port", str(api_port), "--log-level", "warning"],
            cwd=BACKEND, env=env,
        )
        url = f"http://127.0.0.1:{api_port}"
        for _ in range(60):
            try:
                urllib.request.urlopen(f"{url}/health", timeout=1)
                break
            except Exception:
                time.sleep(0.5)
        else:
            print("backend did not start", file=sys.stderr)
            return 1

        defs = {
            "E2E_API_BASE_URL": url,
            "E2E_TOKEN": token(user, 3600, supabase_url),
            "E2E_EXPIRED_TOKEN": token(user, -60, supabase_url),
            "E2E_DISABLED_TOKEN": token(disabled, 3600, supabase_url),
            "E2E_NO_PROFILE_TOKEN": token(no_profile, 3600, supabase_url),
            "E2E_ADMIN_TOKEN": token(admin_user, 3600, supabase_url),
            "E2E_DELETE_TOKEN": deletable["access_token"],
            "E2E_ACCOUNT_PASSWORD": ACCOUNT_PASSWORD,
            "E2E_STORAGE_URL": supabase_url,
        }
        cmd = ["flutter", "test", "test/integration", "-r", "expanded"] + [f"--dart-define={k}={v}" for k, v in defs.items()]
        return subprocess.run(cmd, cwd=MOBILE).returncode
    finally:
        if server:
            server.terminate()
        subprocess.run([f"{bindir}/pg_ctl", "-D", str(data), "-m", "immediate", "stop"], capture_output=True)
        shutil.rmtree(base, ignore_errors=True)


if __name__ == "__main__":
    sys.exit(main())
