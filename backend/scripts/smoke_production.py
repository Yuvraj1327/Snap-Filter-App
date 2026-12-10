#!/usr/bin/env python3
"""Boots the REAL backend in production mode against a throwaway PostgreSQL and checks it.

Verifies: unsafe production configuration is refused at startup; a valid one starts; /health and
/health/ready work; /docs is disabled; CORS allows only the configured https origin; admin
routes need a token. No real Supabase project or credentials are used (test values only).

Usage (from backend/):  .venv/bin/python scripts/smoke_production.py
"""

import glob
import json
import os
import shutil
import socket
import subprocess
import sys
import tempfile
import time
import urllib.error
import urllib.request
from pathlib import Path

import psycopg

BACKEND = Path(__file__).resolve().parents[1]
ROOT = BACKEND.parent
ADMIN_ORIGIN = "https://admin.smoke.test"


def free_port() -> int:
    with socket.socket() as s:
        s.bind(("127.0.0.1", 0))
        return s.getsockname()[1]


def pg_bin() -> str:
    found = shutil.which("initdb")
    if found:
        return str(Path(found).parent)
    for pattern in ("/opt/homebrew/opt/postgresql@*/bin", "/usr/local/opt/postgresql@*/bin", "/usr/lib/postgresql/*/bin"):
        for c in sorted(glob.glob(pattern), reverse=True):
            if (Path(c) / "initdb").exists():
                return c
    sys.exit("PostgreSQL binaries not found: brew install postgresql@16")


def fetch(url: str, headers: dict | None = None, method: str = "GET"):
    req = urllib.request.Request(url, headers=headers or {}, method=method)
    try:
        with urllib.request.urlopen(req, timeout=5) as r:
            return r.status, dict(r.headers), r.read().decode()
    except urllib.error.HTTPError as e:
        return e.code, dict(e.headers), e.read().decode()


results: list[tuple[str, bool]] = []


def check(name: str, ok: bool) -> None:
    results.append((name, ok))
    print(("PASS  " if ok else "FAIL  ") + name)


def main() -> int:
    bindir = pg_bin()
    base = Path(tempfile.mkdtemp(prefix="sfsmoke"))
    data, sock, pg_port = base / "data", base / "s", free_port()
    sock.mkdir()
    proc = None
    try:
        subprocess.run([f"{bindir}/initdb", "-D", str(data), "-U", "postgres", "--auth=trust"], check=True, capture_output=True)
        subprocess.run([f"{bindir}/pg_ctl", "-D", str(data), "-w", "-l", str(base / "pg.log"), "-o", f"-p {pg_port} -k {sock} -c listen_addresses=''", "start"], check=True, capture_output=True)
        with psycopg.connect(f"host={sock} port={pg_port} user=postgres dbname=postgres", autocommit=True) as c:
            c.execute("create database smoke")
        dsn = f"host={sock} port={pg_port} user=postgres dbname=smoke"
        with psycopg.connect(dsn, autocommit=True) as c:
            c.execute((ROOT / "supabase/tests/support/00_supabase_shim.sql").read_text())
            for m in sorted((ROOT / "supabase/migrations").glob("*.sql")):
                c.execute(m.read_text())

        clean = {k: v for k, v in os.environ.items() if not k.startswith(("SUPABASE_", "CORS_", "APP_", "DEBUG", "PUSH_", "FCM_", "GOOGLE_", "APPLE_"))}
        good = {**clean, "APP_ENV": "prod", "SUPABASE_URL": "https://smoke-project.supabase.co", "SUPABASE_DB_URL": dsn,
                "SUPABASE_SERVICE_ROLE_KEY": "smoke-test-only", "SUPABASE_JWT_SECRET": "smoke-test-secret-which-is-long-enough-32b",
                "CORS_ORIGINS": ADMIN_ORIGIN}
        py = [str(BACKEND / ".venv/bin/python"), "-m", "uvicorn", "app.main:app", "--log-level", "warning"]

        # 1) unsafe production configuration must be refused
        bad = subprocess.run(py + ["--port", str(free_port())], cwd=BACKEND, env={**good, "CORS_ORIGINS": "http://localhost:5173", "DEBUG": "true"},
                             capture_output=True, text=True, timeout=30)
        check("unsafe production config is refused at startup (non-zero exit)", bad.returncode != 0)
        check("the refusal names the problems", "unsafe production configuration" in bad.stderr and "CORS_ORIGINS" in bad.stderr)
        check("the refusal prints no secret values", "smoke-test-only" not in bad.stderr + bad.stdout and dsn not in bad.stderr + bad.stdout)

        # 2) valid production configuration starts
        port = free_port()
        proc = subprocess.Popen(py + ["--port", str(port)], cwd=BACKEND, env=good)
        url = f"http://127.0.0.1:{port}"
        for _ in range(60):
            try:
                fetch(f"{url}/health")
                break
            except Exception:
                time.sleep(0.5)
        else:
            check("production server starts", False)
            return 1
        check("production server starts", True)
        check("GET /health -> 200", fetch(f"{url}/health")[0] == 200)
        status, _, body = fetch(f"{url}/health/ready")
        check("GET /health/ready -> 200 with database ok", status == 200 and json.loads(body)["checks"]["database"] == "ok")
        check("/docs, /redoc and /openapi.json are disabled", all(fetch(f"{url}{p}")[0] == 404 for p in ("/docs", "/redoc", "/openapi.json")))
        status, _, body = fetch(f"{url}/api/v1/admin/dashboard")
        check("admin route without a token -> 401 with the error envelope", status == 401 and "error" in json.loads(body))
        status, _, body = fetch(f"{url}/api/v1/admin/dashboard", {"Authorization": "Bearer not-a-jwt"})
        check("admin route with a garbage token -> 401", status == 401)
        allowed = fetch(f"{url}/api/v1/admin/dashboard", {"Origin": ADMIN_ORIGIN, "Access-Control-Request-Method": "GET"}, "OPTIONS")[1]
        check("CORS allows the configured admin origin", allowed.get("access-control-allow-origin") == ADMIN_ORIGIN)
        for origin in ("http://localhost:5173", "https://evil.example"):
            other = fetch(f"{url}/api/v1/admin/dashboard", {"Origin": origin, "Access-Control-Request-Method": "GET"}, "OPTIONS")[1]
            check(f"CORS refuses {origin}", other.get("access-control-allow-origin") is None)
    finally:
        if proc:
            proc.terminate()
        subprocess.run([f"{bindir}/pg_ctl", "-D", str(data), "-m", "immediate", "stop"], capture_output=True)
        shutil.rmtree(base, ignore_errors=True)
    failed = [n for n, ok in results if not ok]
    print(f"\n{len(results) - len(failed)}/{len(results)} checks passed")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
