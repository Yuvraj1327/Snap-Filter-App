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
import time
import urllib.request
import uuid
from datetime import datetime, timedelta, timezone
from pathlib import Path

import jwt
import psycopg

ROOT = Path(__file__).resolve().parents[3]
BACKEND = ROOT / "backend"
MOBILE = ROOT / "mobile"
SECRET = "e2e-test-secret-which-is-long-enough-32b"
SUPABASE_URL = "https://e2e-project.supabase.co"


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


def token(sub: uuid.UUID, seconds: int) -> str:
    now = datetime.now(timezone.utc)
    return jwt.encode(
        {"sub": str(sub), "aud": "authenticated", "role": "authenticated",
         "iss": f"{SUPABASE_URL}/auth/v1", "iat": now - timedelta(hours=2), "exp": now + timedelta(seconds=seconds)},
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
        user, disabled, no_profile = uuid.uuid4(), uuid.uuid4(), uuid.uuid4()
        with psycopg.connect(dsn, autocommit=True) as c:
            c.execute((ROOT / "supabase/tests/support/00_supabase_shim.sql").read_text())
            for m in sorted((ROOT / "supabase/migrations").glob("*.sql")):
                c.execute(m.read_text())
            # The handle_new_user() trigger creates the profile, as on signup.
            c.execute("insert into auth.users (id, email, raw_user_meta_data) values (%s, 'e2e@example.test', '{\"full_name\": \"E2E User\"}')", [user])
            c.execute("insert into auth.users (id, email) values (%s, 'off@example.test')", [disabled])
            c.execute("update public.profiles set is_active = false where id = %s", [disabled])

        api_port = free_port()
        env = {**os.environ, "SUPABASE_URL": SUPABASE_URL, "SUPABASE_JWT_SECRET": SECRET, "SUPABASE_DB_URL": dsn, "APP_ENV": "dev"}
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
            "E2E_TOKEN": token(user, 3600),
            "E2E_EXPIRED_TOKEN": token(user, -60),
            "E2E_DISABLED_TOKEN": token(disabled, 3600),
            "E2E_NO_PROFILE_TOKEN": token(no_profile, 3600),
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
