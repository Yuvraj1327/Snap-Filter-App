#!/usr/bin/env python3
"""On-device end-to-end run: Flutter app on an emulator/device -> stand-in Supabase
Auth -> REAL FastAPI backend -> REAL PostgreSQL with all migrations.

Usage (from mobile/):  ../backend/.venv/bin/python test/integration/run_on_device.py [device-id]
Needs a running Android emulator (or device) and PostgreSQL 16 binaries.
The stand-in auth server (fake_supabase_auth.py) is NOT Supabase; a live Supabase
project is still needed for the final real-world verification.
"""

import os
import shutil
import subprocess
import sys
import tempfile
import threading
import time
import urllib.request
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
from fake_supabase_auth import FakeSupabaseAuth  # noqa: E402
import run_against_local_backend as base  # noqa: E402

ADB = Path.home() / "Library/Android/sdk/platform-tools/adb"
HOST_FROM_DEVICE = "10.0.2.2"  # Android emulator -> host loopback


def main() -> int:
    device = sys.argv[1] if len(sys.argv) > 1 else "emulator-5554"
    bindir = base.pg_bin()
    tmp = Path(tempfile.mkdtemp(prefix="sfdev"))
    data, sock, port = tmp / "data", tmp / "s", base.free_port()
    sock.mkdir()
    server = None
    try:
        subprocess.run([f"{bindir}/initdb", "-D", str(data), "-U", "postgres", "--auth=trust"], check=True, capture_output=True)
        subprocess.run([f"{bindir}/pg_ctl", "-D", str(data), "-w", "-l", str(tmp / "pg.log"),
                        "-o", f"-p {port} -k {sock} -c listen_addresses=''", "start"], check=True, capture_output=True)
        import psycopg
        with psycopg.connect(f"host={sock} port={port} user=postgres dbname=postgres", autocommit=True) as c:
            c.execute("create database dev")
        dsn = f"host={sock} port={port} user=postgres dbname=dev"
        with psycopg.connect(dsn, autocommit=True) as c:
            c.execute((base.ROOT / "supabase/tests/support/00_supabase_shim.sql").read_text())
            for m in sorted((base.ROOT / "supabase/migrations").glob("*.sql")):
                c.execute(m.read_text())

        auth_port, api_port = base.free_port(), base.free_port()
        auth_url = f"http://{HOST_FROM_DEVICE}:{auth_port}"
        fake = FakeSupabaseAuth(dsn, base.SECRET, f"{auth_url}/auth/v1", auth_port)
        threading.Thread(target=fake.server.serve_forever, daemon=True).start()

        env = {**os.environ, "SUPABASE_URL": auth_url, "SUPABASE_JWT_SECRET": base.SECRET, "SUPABASE_DB_URL": dsn, "APP_ENV": "dev"}
        server = subprocess.Popen(
            [str(base.BACKEND / ".venv/bin/python"), "-m", "uvicorn", "app.main:app", "--host", "0.0.0.0",
             "--port", str(api_port), "--log-level", "warning"], cwd=base.BACKEND, env=env)
        for _ in range(60):
            try:
                urllib.request.urlopen(f"http://127.0.0.1:{api_port}/health", timeout=1)
                break
            except Exception:
                time.sleep(0.5)
        else:
            print("backend did not start", file=sys.stderr)
            return 1

        defs = [f"--dart-define=APP_ENV=dev", f"--dart-define=API_BASE_URL=http://{HOST_FROM_DEVICE}:{api_port}",
                f"--dart-define=SUPABASE_URL={auth_url}", "--dart-define=SUPABASE_ANON_KEY=local-test-key"]
        if os.environ.get("SERVE"):
            # Keep the services up so the app can be driven manually (adb / by hand).
            subprocess.run(["flutter", "build", "apk", "--debug", *defs], cwd=base.MOBILE, check=True, capture_output=True)
            apk = base.MOBILE / "build/app/outputs/flutter-apk/app-debug.apk"
            subprocess.run([str(ADB), "-s", device, "install", "-r", str(apk)], check=True, capture_output=True)
            print(f"READY auth={auth_url} api=http://127.0.0.1:{api_port} fake_auth_local=http://127.0.0.1:{auth_port}", flush=True)
            time.sleep(int(os.environ["SERVE"]))
            return 0
        rc = subprocess.run(["flutter", "test", "integration_test", "-d", device, *defs], cwd=base.MOBILE).returncode
        if rc != 0:
            return rc

        # Restart persistence: install the normal debug build over the test build
        # (same package, data kept), launch it cold, and check it lands on Home.
        subprocess.run(["flutter", "build", "apk", "--debug", *defs], cwd=base.MOBILE, check=True, capture_output=True)
        apk = base.MOBILE / "build/app/outputs/flutter-apk/app-debug.apk"
        pkg = "com.example.snap_filter_app"
        subprocess.run([str(ADB), "-s", device, "install", "-r", str(apk)], check=True, capture_output=True)
        subprocess.run([str(ADB), "-s", device, "shell", "am", "force-stop", pkg], check=True)
        subprocess.run([str(ADB), "-s", device, "shell", "monkey", "-p", pkg, "-c", "android.intent.category.LAUNCHER", "1"],
                       check=True, capture_output=True)
        time.sleep(12)
        shot = os.environ.get("PERSISTENCE_SCREENSHOT", str(tmp / "after_restart.png"))
        with open(shot, "wb") as f:
            subprocess.run([str(ADB), "-s", device, "exec-out", "screencap", "-p"], stdout=f, check=True)
        print(f"Cold-start screenshot: {shot}")
        return 0
    finally:
        if server:
            server.terminate()
        subprocess.run([f"{bindir}/pg_ctl", "-D", str(data), "-m", "immediate", "stop"], capture_output=True)
        if not os.environ.get("KEEP_TMP"):
            shutil.rmtree(tmp, ignore_errors=True)


if __name__ == "__main__":
    sys.exit(main())
