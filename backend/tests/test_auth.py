"""Token verification, authentication failures and role-based authorization."""

import uuid
from datetime import datetime, timedelta, timezone

import jwt
import pytest
from cryptography.hazmat.primitives.asymmetric import ec
from fastapi.testclient import TestClient

from app.config import Settings
from app.core.exceptions import UnauthorizedError
from app.core.security import TokenVerifier
from app.main import create_app
from tests.conftest import ISSUER, JWT_SECRET, SUPABASE_URL, make_token

ME = "/api/v1/users/me"


def code(res) -> str:
    return res.json()["error"]["code"]


# ------------------------------------------------------------------ authentication failures
def test_missing_token_is_401(client):
    res = client.get(ME)
    assert res.status_code == 401
    assert code(res) == "missing_token"
    assert res.headers["www-authenticate"] == "Bearer"


def test_garbage_token_is_401(client):
    res = client.get(ME, headers={"Authorization": "Bearer not-a-jwt"})
    assert res.status_code == 401
    assert code(res) == "invalid_token"


def test_non_bearer_scheme_is_401(client):
    res = client.get(ME, headers={"Authorization": "Basic abc"})
    assert res.status_code == 401


def test_expired_token_is_401(client, customer):
    token = make_token(customer.id, expires_in=-120)
    res = client.get(ME, headers={"Authorization": f"Bearer {token}"})
    assert res.status_code == 401
    assert code(res) == "token_expired"


@pytest.mark.parametrize(
    "overrides",
    [
        {"secret": "a-completely-different-signing-secret-xx"},  # forged signature
        {"aud": "something-else"},
        {"iss": "https://other.example/auth/v1"},
        {"role": "anon"},
        {"role": "service_role"},
    ],
    ids=["wrong-signature", "wrong-audience", "wrong-issuer", "anon-role", "service-role"],
)
def test_untrusted_tokens_are_rejected(client, customer, overrides):
    token = make_token(customer.id, **overrides)
    res = client.get(ME, headers={"Authorization": f"Bearer {token}"})
    assert res.status_code == 401
    assert code(res) == "invalid_token"


def test_unsigned_alg_none_token_is_rejected(client, customer):
    token = jwt.encode(
        {"sub": str(customer.id), "aud": "authenticated", "role": "authenticated", "iss": ISSUER,
         "exp": datetime.now(timezone.utc) + timedelta(hours=1)},
        key=None,
        algorithm="none",
    )
    res = client.get(ME, headers={"Authorization": f"Bearer {token}"})
    assert res.status_code == 401


def test_token_without_a_valid_user_id_is_rejected(client):
    res = client.get(ME, headers={"Authorization": f"Bearer {make_token('not-a-uuid')}"})
    assert res.status_code == 401


def test_unauthenticated_requests_never_touch_the_database():
    # No DB configured at all: a bad token must still be a 401, not a 503.
    settings = Settings(_env_file=None, supabase_url=SUPABASE_URL, supabase_jwt_secret=JWT_SECRET)
    with TestClient(create_app(settings)) as c:
        assert c.get(ME).status_code == 401


# ------------------------------------------------------------------ account status
def test_valid_token_without_profile_is_403(client):
    token = make_token(uuid.uuid4())
    res = client.get(ME, headers={"Authorization": f"Bearer {token}"})
    assert res.status_code == 403
    assert code(res) == "profile_not_found"


def test_disabled_account_is_403_even_with_valid_token(client, make_user):
    user = make_user(is_active=False)
    res = client.get(ME, headers=user.headers)
    assert res.status_code == 403
    assert code(res) == "account_disabled"


# ------------------------------------------------------------------ verify + permissions
def test_verify_endpoint(client, customer):
    res = client.get("/api/v1/auth/verify", headers=customer.headers)
    assert res.status_code == 200
    body = res.json()
    assert body["valid"] is True
    assert body["user_id"] == str(customer.id)
    assert body["role"] == "customer"
    assert body["is_admin"] is False
    assert body["token_expires_at"]


def test_permissions_for_customer_and_admin(client, customer, admin):
    c = client.get("/api/v1/auth/permissions", headers=customer.headers).json()
    a = client.get("/api/v1/auth/permissions", headers=admin.headers).json()
    assert (c["is_customer"], c["is_admin"]) == (True, False)
    assert (a["is_customer"], a["is_admin"]) == (False, True)


def test_role_comes_from_database_not_token_claims(client, customer):
    token = make_token(
        customer.id,
        extra={"app_metadata": {"role": "admin"}, "user_metadata": {"role": "admin"}, "user_role": "admin"},
    )
    headers = {"Authorization": f"Bearer {token}"}
    assert client.get("/api/v1/auth/permissions", headers=headers).json()["is_admin"] is False
    res = client.get("/api/v1/admin/dashboard", headers=headers)
    assert res.status_code == 403
    assert code(res) == "admin_required"


def test_role_changes_apply_immediately_without_new_token(client, db, customer):
    assert client.get("/api/v1/admin/dashboard", headers=customer.headers).status_code == 403
    db.execute("update public.profiles set role = 'admin' where id = %s", [customer.id])
    assert client.get("/api/v1/admin/dashboard", headers=customer.headers).status_code == 200
    db.execute("update public.profiles set role = 'customer' where id = %s", [customer.id])
    assert client.get("/api/v1/admin/dashboard", headers=customer.headers).status_code == 403


def test_disabled_admin_loses_admin_access(client, db, admin):
    db.execute("update public.profiles set is_active = false where id = %s", [admin.id])
    res = client.get("/api/v1/admin/dashboard", headers=admin.headers)
    assert res.status_code == 403
    assert code(res) == "account_disabled"


# ------------------------------------------------------------------ admin routes: every one is protected
def _admin_operations(app):
    schema = app.openapi()
    for path, operations in schema["paths"].items():
        if path.startswith("/api/v1/admin/"):
            for method in operations:
                yield method.upper(), path


def test_every_admin_endpoint_rejects_anonymous_and_customers(client, customer):
    ops = list(_admin_operations(client.app))
    assert len(ops) >= 30, "admin route discovery failed"
    some_id = str(uuid.uuid4())
    for method, template in ops:
        url = (
            template.replace("{category_id}", some_id)
            .replace("{filter_id}", some_id)
            .replace("{user_id}", some_id)
            .replace("{plan_id}", some_id)
            .replace("{subscription_id}", some_id)
            .replace("{notification_id}", some_id)
            .replace("{feedback_id}", some_id)
            .replace("{referral_id}", some_id)
            .replace("{item_id}", some_id)
            .replace("{code}", "xx")
        )
        assert "{" not in url, f"unfilled path parameter in {template}"
        anonymous = client.request(method, url, json={})
        assert anonymous.status_code == 401, f"{method} {template} allowed anonymous access"
        as_customer = client.request(method, url, json={}, headers=customer.headers)
        assert as_customer.status_code == 403, f"{method} {template} allowed a customer"
        assert code(as_customer) == "admin_required"


# ------------------------------------------------------------------ asymmetric (JWKS) projects
class _FakeJwks:
    def __init__(self, public_key):
        self.key = public_key

    def get_signing_key_from_jwt(self, token):
        class Signing:  # mimics jwt.PyJWK
            key = self.key

        return Signing()


def _es256_token(private_key, user_id, **claims):
    now = datetime.now(timezone.utc)
    payload = {"sub": str(user_id), "aud": "authenticated", "role": "authenticated", "iss": ISSUER,
               "exp": now + timedelta(hours=1), **claims}
    return jwt.encode(payload, private_key, algorithm="ES256", headers={"kid": "test-key"})


def test_asymmetric_tokens_are_verified_against_jwks():
    settings = Settings(_env_file=None, supabase_url=SUPABASE_URL)  # no HS256 secret
    verifier = TokenVerifier(settings)
    signing_key = ec.generate_private_key(ec.SECP256R1())
    verifier._jwks = _FakeJwks(signing_key.public_key())

    user_id = uuid.uuid4()
    claims = verifier.verify(_es256_token(signing_key, user_id, email="a@b.test"))
    assert claims.user_id == user_id
    assert claims.email == "a@b.test"

    attacker_key = ec.generate_private_key(ec.SECP256R1())
    with pytest.raises(UnauthorizedError):
        verifier.verify(_es256_token(attacker_key, user_id))


def test_hs256_token_is_refused_when_no_secret_is_configured():
    verifier = TokenVerifier(Settings(_env_file=None, supabase_url=SUPABASE_URL))
    with pytest.raises(UnauthorizedError):
        verifier.verify(make_token(uuid.uuid4()))
