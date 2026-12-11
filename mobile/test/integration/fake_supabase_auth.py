"""A minimal stand-in for Supabase Auth (GoTrue) for on-device testing ONLY.

It is NOT Supabase: it implements just the endpoints the app uses (signup, resend,
password + refresh-token grants, logout, admin delete-user) and mints HS256 tokens that the real
FastAPI backend accepts. Users are written to `auth.users` of the throwaway
database, so the real `handle_new_user()` trigger creates profiles.
Test hooks: GET /_confirm?email=...   GET /_revoke_refresh_tokens
"""

import json
import re
import secrets
import uuid
from datetime import datetime, timedelta, timezone
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, urlparse

import jwt
import psycopg


class FakeSupabaseAuth:
    def __init__(self, dsn: str, jwt_secret: str, issuer: str, port: int, access_ttl: int = 3600,
                 service_key: str = "test-only-service-role-key"):
        self.service_key = service_key
        self.dsn, self.secret, self.issuer, self.port, self.ttl = dsn, jwt_secret, issuer, port, access_ttl
        self.users: dict[str, dict] = {}  # email -> {id, password, confirmed}
        self.refresh: dict[str, str] = {}  # refresh token -> email
        outer = self

        class Handler(BaseHTTPRequestHandler):
            def log_message(self, *a):  # quiet
                pass

            def _send(self, status, body=None):
                data = b"" if body is None else json.dumps(body).encode()
                self.send_response(status)
                if body is not None:
                    self.send_header("Content-Type", "application/json")
                self.send_header("Content-Length", str(len(data)))
                self.end_headers()
                self.wfile.write(data)

            def _body(self):
                n = int(self.headers.get("Content-Length") or 0)
                return json.loads(self.rfile.read(n) or b"{}")

            def do_GET(self):
                u = urlparse(self.path)
                q = parse_qs(u.query)
                if u.path == "/_confirm":
                    outer.users[q["email"][0].lower()]["confirmed"] = True
                    return self._send(200, {})
                if u.path == "/_revoke_refresh_tokens":
                    outer.refresh.clear()
                    return self._send(200, {})
                self._send(404, {"msg": "not found"})

            def do_POST(self):
                u = urlparse(self.path)
                q = parse_qs(u.query)
                b = self._body()
                try:
                    if u.path == "/auth/v1/signup":
                        return outer.signup(self, b)
                    if u.path == "/auth/v1/resend":
                        return self._send(200, {})
                    if u.path == "/auth/v1/token":
                        return outer.token(self, q.get("grant_type", [""])[0], b)
                    if u.path == "/auth/v1/logout":
                        outer.refresh.clear()
                        return self._send(204)
                except Exception as e:  # surface test-server bugs clearly
                    return self._send(500, {"msg": f"fake auth error: {e}"})
                self._send(404, {"msg": "not found"})

            def do_DELETE(self):
                m = re.fullmatch(r"/auth/v1/admin/users/([0-9a-f-]+)", urlparse(self.path).path)
                self._body()
                if not m:
                    return self._send(404, {"msg": "not found"})
                if self.headers.get("Authorization") != f"Bearer {outer.service_key}":
                    return outer._err(self, 401, "not_admin", "A service role key is required")
                outer.delete_user(m.group(1))
                self._send(200, {})

        self.server = ThreadingHTTPServer(("0.0.0.0", port), Handler)

    # -- helpers -----------------------------------------------------------
    def _err(self, h, status, code, msg):
        h._send(status, {"code": status, "error_code": code, "msg": msg})

    def _user_json(self, email):
        u = self.users[email]
        return {"id": u["id"], "aud": "authenticated", "role": "authenticated", "email": email,
                "app_metadata": {}, "user_metadata": u["meta"], "created_at": "2026-12-09T00:00:00Z"}

    def _session(self, email):
        now = datetime.now(timezone.utc)
        access = jwt.encode(
            {"sub": self.users[email]["id"], "aud": "authenticated", "role": "authenticated",
             "iss": self.issuer, "iat": now, "exp": now + timedelta(seconds=self.ttl), "email": email},
            self.secret, algorithm="HS256")
        refresh = secrets.token_hex(8)
        self.refresh[refresh] = email
        return {"access_token": access, "refresh_token": refresh, "expires_in": self.ttl,
                "token_type": "bearer", "user": self._user_json(email)}

    def delete_user(self, uid: str) -> None:
        # Like GoTrue: removing the auth user cascades (via the real FKs) to the profile and its data.
        with psycopg.connect(self.dsn, autocommit=True) as c:
            c.execute("delete from auth.users where id = %s", [uid])
        for email in [e for e, u in self.users.items() if u["id"] == uid]:
            del self.users[email]
            for r in [r for r, e in self.refresh.items() if e == email]:
                del self.refresh[r]

    # -- endpoints -----------------------------------------------------------
    def signup(self, h, b):
        email = b["email"].strip().lower()
        if email in self.users:
            return self._err(h, 422, "user_already_exists", "User already registered")
        uid = str(uuid.uuid4())
        meta = b.get("data") or {}
        with psycopg.connect(self.dsn, autocommit=True) as c:
            c.execute("insert into auth.users (id, email, raw_user_meta_data) values (%s, %s, %s)",
                      [uid, email, json.dumps(meta)])
        self.users[email] = {"id": uid, "password": b["password"], "confirmed": False, "meta": meta}
        h._send(200, self._user_json(email))  # no session: email confirmation required

    def token(self, h, grant, b):
        if grant == "password":
            u = self.users.get(b.get("email", "").strip().lower())
            if not u or u["password"] != b.get("password"):
                return self._err(h, 400, "invalid_credentials", "Invalid login credentials")
            if not u["confirmed"]:
                return self._err(h, 400, "email_not_confirmed", "Email not confirmed")
            return h._send(200, self._session(b["email"].strip().lower()))
        if grant == "refresh_token":
            email = self.refresh.pop(b.get("refresh_token", ""), None)
            if not email:
                return self._err(h, 400, "refresh_token_not_found", "Invalid Refresh Token")
            return h._send(200, self._session(email))
        self._err(h, 400, "validation_failed", "unsupported grant_type")
