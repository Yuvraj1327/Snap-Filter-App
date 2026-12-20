"""Test fixtures.

Database tests run against a REAL throwaway PostgreSQL started for the test session:
the Supabase compatibility shim and every migration in supabase/migrations are
applied, so tests exercise the actual Step 2 schema, constraints and triggers.
If PostgreSQL binaries are not installed (`brew install postgresql@16`), database
tests are skipped; the rest still run.

External services are replaced by fakes (storage, push provider). No real
Supabase project or credentials are used; tokens are minted with a test secret.
"""

import glob
import shutil
import socket
import subprocess
import tempfile
import uuid
from dataclasses import dataclass, field
from datetime import datetime, timedelta, timezone
from pathlib import Path
from typing import Any, Callable, Sequence

import jwt
import psycopg
import pytest
from fastapi.testclient import TestClient
from psycopg.rows import dict_row

from app.config import Settings
from app.core.exceptions import BadGatewayError
from app.integrations.push import PushMessage, PushResult
from app.integrations.storage import SignedUpload
from app.main import create_app

ROOT = Path(__file__).resolve().parents[2]
SHIM = ROOT / "supabase" / "tests" / "support" / "00_supabase_shim.sql"
MIGRATIONS = sorted((ROOT / "supabase" / "migrations").glob("*.sql"))

JWT_SECRET = "unit-test-secret-which-is-long-enough-32b"
SUPABASE_URL = "https://test-project.supabase.co"
ISSUER = f"{SUPABASE_URL}/auth/v1"
ADMIN_ORIGIN = "http://localhost:5173"


# --------------------------------------------------------------------------- postgres
def _find_pg_bin() -> str | None:
    found = shutil.which("initdb")
    if found:
        return str(Path(found).parent)
    for pattern in (
        "/opt/homebrew/opt/postgresql@*/bin",
        "/usr/local/opt/postgresql@*/bin",
        "/usr/lib/postgresql/*/bin",
    ):
        for candidate in sorted(glob.glob(pattern), reverse=True):
            if (Path(candidate) / "initdb").exists():
                return candidate
    return None


def _free_port() -> int:
    with socket.socket() as s:
        s.bind(("127.0.0.1", 0))
        return s.getsockname()[1]


@pytest.fixture(scope="session")
def database_url():
    bindir = _find_pg_bin()
    if bindir is None:
        pytest.skip("PostgreSQL binaries not found; run `brew install postgresql@16` to enable DB tests")

    base = Path(tempfile.mkdtemp(prefix="sfpg"))
    data, sock, port = base / "data", base / "s", _free_port()
    sock.mkdir()
    try:
        subprocess.run(
            [f"{bindir}/initdb", "-D", str(data), "-U", "postgres", "--auth=trust", "--encoding=UTF8"],
            check=True,
            capture_output=True,
        )
        subprocess.run(
            [
                f"{bindir}/pg_ctl", "-D", str(data), "-w", "-l", str(base / "pg.log"),
                "-o", f"-p {port} -k {sock} -c listen_addresses=''", "start",
            ],
            check=True,
            capture_output=True,
        )
        admin_dsn = f"host={sock} port={port} user=postgres dbname=postgres"
        with psycopg.connect(admin_dsn, autocommit=True) as conn:
            conn.execute("create database snapfilter_test")
        dsn = f"host={sock} port={port} user=postgres dbname=snapfilter_test"
        with psycopg.connect(dsn, autocommit=True) as conn:
            conn.execute(SHIM.read_text())
            for migration in MIGRATIONS:
                conn.execute(migration.read_text())
        yield dsn
    finally:
        subprocess.run([f"{bindir}/pg_ctl", "-D", str(data), "-m", "immediate", "stop"], capture_output=True)
        shutil.rmtree(base, ignore_errors=True)


@pytest.fixture
def db(database_url):
    """Superuser connection (bypasses RLS) with every table emptied before the test."""
    with psycopg.connect(database_url, autocommit=True, row_factory=dict_row) as conn:
        conn.execute(
            "truncate auth.users, public.filter_categories, public.subscription_plans, "
            "public.notifications, public.app_settings, public.app_languages restart identity cascade"
        )
        # The migration seeds these defaults; restore them so every test starts from a fresh install.
        conn.execute("insert into public.app_settings (id) values (1)")
        conn.execute(
            "insert into public.app_languages (code, name, native_name, is_default, sort_order) "
            "values ('en', 'English', 'English', true, 0)"
        )
        yield conn


# --------------------------------------------------------------------------- fakes
class FakeStorage:
    """In-memory stand-in for Supabase Storage."""

    def __init__(self) -> None:
        self.objects: set[tuple[str, str]] = set()
        self.removed: list[tuple[str, str]] = []
        self.blobs: dict[tuple[str, str], bytes] = {}
        self.fail = False
        self.fail_uploads_after: int | None = None  # fail every upload after this many succeeded
        self._uploads = 0

    def _check(self) -> None:
        if self.fail:
            raise BadGatewayError("File storage is unavailable.", code="storage_error")

    def sign_download(self, bucket: str, path: str, expires_in: int) -> str:
        self._check()
        return f"https://signed.test/{bucket}/{path}?token=t&ttl={expires_in}"

    def sign_downloads(self, bucket: str, paths: list[str], expires_in: int) -> dict[str, str | None]:
        self._check()
        return {p: self.sign_download(bucket, p, expires_in) for p in paths}

    def create_upload_url(self, bucket: str, path: str) -> SignedUpload:
        self._check()
        return SignedUpload(path=path, upload_url=f"https://upload.test/{bucket}/{path}?token=up", token="up")

    def exists(self, bucket: str, path: str) -> bool:
        self._check()
        return (bucket, path) in self.objects

    def upload(self, bucket: str, path: str, data: bytes, content_type: str) -> None:
        self._check()
        if self.fail_uploads_after is not None and self._uploads >= self.fail_uploads_after:
            raise BadGatewayError("File storage is unavailable.", code="storage_error")
        if (bucket, path) in self.objects:  # Supabase is called with x-upsert: false: an existing key is refused
            raise BadGatewayError(f"{bucket}/{path} already exists (upsert is off).", code="storage_conflict")
        self._uploads += 1
        self.objects.add((bucket, path))
        self.blobs[(bucket, path)] = data

    def download(self, bucket: str, path: str) -> bytes:
        self._check()
        return self.blobs[(bucket, path)]

    def remove(self, bucket: str, paths: list[str]) -> None:
        self._check()
        for p in paths:
            self.removed.append((bucket, p))
            self.objects.discard((bucket, p))
            self.blobs.pop((bucket, p), None)


class FakePush:
    """Push provider that records messages; tokens in `fail_tokens` are rejected."""

    def __init__(self) -> None:
        self.messages: list[PushMessage] = []
        self.fail_tokens: set[str] = set()

    def send(self, messages: Sequence[PushMessage]) -> list[PushResult]:
        self.messages.extend(messages)
        return [
            PushResult(m.token, False, "invalid token") if m.token in self.fail_tokens else PushResult(m.token, True)
            for m in messages
        ]


class FakeAuthAdmin:
    """Stand-in for Supabase Auth's password check and admin delete.

    `delete_user` removes the row from the real `auth.users` table of the throwaway database, so
    the schema's ON DELETE CASCADE / SET NULL rules are what the tests observe.
    """

    def __init__(self, db) -> None:
        self._db = db
        self.passwords: dict[str, str] = {}
        self.deleted: list[uuid.UUID] = []
        self.fail = False

    def verify_password(self, email: str, password: str) -> bool:
        if self.fail:
            raise BadGatewayError("The sign-in service is unavailable.", code="auth_error")
        return self.passwords.get(email) == password

    def delete_user(self, user_id: uuid.UUID) -> None:
        if self.fail:
            raise BadGatewayError("The account service is unavailable.", code="auth_error")
        self.deleted.append(user_id)
        self._db.execute("delete from auth.users where id = %s", [user_id])


@pytest.fixture
def storage() -> FakeStorage:
    return FakeStorage()


@pytest.fixture
def auth_admin(db) -> FakeAuthAdmin:
    return FakeAuthAdmin(db)


@pytest.fixture
def push() -> FakePush:
    return FakePush()


# --------------------------------------------------------------------------- app / client
@pytest.fixture
def settings(database_url) -> Settings:
    return Settings(
        _env_file=None,
        app_env="dev",
        supabase_url=SUPABASE_URL,
        supabase_anon_key="anon-test-key",
        supabase_service_role_key="service-role-test-key",
        supabase_jwt_secret=JWT_SECRET,
        supabase_db_url=database_url,
        cors_origins=ADMIN_ORIGIN,
        db_pool_min_size=1,
        db_pool_max_size=4,
    )


@pytest.fixture
def client(settings, storage, push, db, auth_admin):
    app = create_app(settings, storage=storage, push_provider=push, auth_admin=auth_admin)
    with TestClient(app) as c:
        yield c


# --------------------------------------------------------------------------- tokens & users
def make_token(
    user_id: uuid.UUID | str,
    *,
    expires_in: int = 3600,
    aud: str = "authenticated",
    role: str = "authenticated",
    iss: str = ISSUER,
    secret: str = JWT_SECRET,
    algorithm: str = "HS256",
    extra: dict[str, Any] | None = None,
) -> str:
    now = datetime.now(timezone.utc)
    payload = {
        "sub": str(user_id),
        "aud": aud,
        "role": role,
        "iss": iss,
        "iat": now,
        "exp": now + timedelta(seconds=expires_in),
        **(extra or {}),
    }
    return jwt.encode(payload, secret, algorithm=algorithm)


@dataclass
class TestUser:
    __test__ = False  # not a pytest test class

    id: uuid.UUID
    email: str
    headers: dict[str, str] = field(default_factory=dict)


@pytest.fixture
def make_user(db) -> Callable[..., TestUser]:
    """Create an auth user (the signup trigger creates the profile), optionally
    promoted to admin / disabled, and return it with ready-to-use auth headers."""

    def _make(
        email: str | None = None,
        *,
        role: str = "customer",
        is_active: bool = True,
        full_name: str | None = None,
    ) -> TestUser:
        user_id = uuid.uuid4()
        email = email or f"user-{user_id.hex[:8]}@example.test"
        db.execute("insert into auth.users (id, email) values (%s, %s)", [user_id, email])
        if role != "customer" or not is_active or full_name:
            db.execute(
                "update public.profiles set role = %s, is_active = %s, full_name = %s where id = %s",
                [role, is_active, full_name, user_id],
            )
        return TestUser(user_id, email, {"Authorization": f"Bearer {make_token(user_id)}"})

    return _make


@pytest.fixture
def customer(make_user) -> TestUser:
    return make_user("customer@example.test", full_name="Casey Customer")


@pytest.fixture
def other_customer(make_user) -> TestUser:
    return make_user("other@example.test", full_name="Olivia Other")


@pytest.fixture
def admin(make_user) -> TestUser:
    return make_user("admin@example.test", role="admin", full_name="Ada Admin")


# --------------------------------------------------------------------------- data builders
@pytest.fixture
def make_category(db) -> Callable[..., uuid.UUID]:
    def _make(name: str | None = None, *, is_active: bool = True, sort_order: int = 0) -> uuid.UUID:
        return db.execute(
            "insert into public.filter_categories (name, is_active, sort_order) values (%s, %s, %s) returning id",
            [name or f"Category {uuid.uuid4().hex[:6]}", is_active, sort_order],
        ).fetchone()["id"]

    return _make


@pytest.fixture
def make_filter(db, storage) -> Callable[..., uuid.UUID]:
    """Insert a filter. Active filters get real-looking asset/thumbnail paths and the
    matching fake storage objects."""

    def _make(
        category_id: uuid.UUID,
        name: str | None = None,
        *,
        is_active: bool = True,
        with_assets: bool | None = None,
        sort_order: int = 0,
        description: str | None = None,
    ) -> uuid.UUID:
        fid = uuid.uuid4()
        with_assets = is_active if with_assets is None else with_assets
        asset = f"{fid}/asset-lens.bin" if with_assets else None
        thumb = f"{fid}/thumbnail-thumb.png" if with_assets else None
        preview = f"{fid}/preview-large.png" if with_assets else None
        db.execute(
            """insert into public.filters
                 (id, category_id, name, description, asset_path, thumbnail_path, preview_path, is_active, sort_order)
               values (%s, %s, %s, %s, %s, %s, %s, %s, %s)""",
            [fid, category_id, name or f"Filter {fid.hex[:6]}", description, asset, thumb, preview, is_active, sort_order],
        )
        if with_assets:
            storage.objects.update({("filter-assets", asset), ("filter-previews", thumb), ("filter-previews", preview)})
        return fid

    return _make


@pytest.fixture
def make_plan(db) -> Callable[..., uuid.UUID]:
    def _make(name: str | None = None, *, is_active: bool = True, duration_days: int = 30, price: float = 99) -> uuid.UUID:
        return db.execute(
            """insert into public.subscription_plans (name, price_amount, currency_code, duration_days, is_active)
               values (%s, %s, 'INR', %s, %s) returning id""",
            [name or f"Plan {uuid.uuid4().hex[:6]}", price, duration_days, is_active],
        ).fetchone()["id"]

    return _make
