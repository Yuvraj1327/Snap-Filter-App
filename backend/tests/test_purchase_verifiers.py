"""Store verifiers against recorded-shape HTTP replies (no network, no real credentials)."""

import base64
import json
import time
from datetime import datetime, timedelta, timezone

import httpx
import jwt
import pytest
from cryptography.hazmat.primitives import serialization
from cryptography.hazmat.primitives.asymmetric import ec, rsa

from app.config import Settings
from app.core.exceptions import (
    BadGatewayError,
    NotImplementedFeatureError,
    ServiceUnavailableError,
    UnprocessableError,
)
from app.integrations.google_auth import ServiceAccountTokenSource, load_service_account
from app.integrations.purchases import (
    AppStoreVerifier,
    CompositePurchaseVerifier,
    GooglePlayVerifier,
    UnconfiguredPurchaseVerifier,
    create_purchase_verifier,
)

NOW = datetime.now(timezone.utc)


def iso(days: float) -> str:
    return (NOW + timedelta(days=days)).strftime("%Y-%m-%dT%H:%M:%S.%fZ")


def ms(days: float) -> int:
    return int((NOW + timedelta(days=days)).timestamp() * 1000)


# --------------------------------------------------------------------- keys
def _rsa_pem() -> str:
    key = rsa.generate_private_key(public_exponent=65537, key_size=2048)
    return key.private_bytes(
        serialization.Encoding.PEM, serialization.PrivateFormat.PKCS8, serialization.NoEncryption()
    ).decode()


def _ec_pem() -> str:
    key = ec.generate_private_key(ec.SECP256R1())
    return key.private_bytes(
        serialization.Encoding.PEM, serialization.PrivateFormat.PKCS8, serialization.NoEncryption()
    ).decode()


SERVICE_ACCOUNT = {
    "type": "service_account",
    "project_id": "demo-project",
    "client_email": "svc@demo-project.iam.gserviceaccount.com",
    "private_key": _rsa_pem(),
}
APPLE_KEY = _ec_pem()


# --------------------------------------------------------------------- Google auth
def make_google(handler):
    calls = {"token": 0}

    def route(request: httpx.Request) -> httpx.Response:
        if request.url.host == "oauth2.googleapis.com":
            calls["token"] += 1
            return httpx.Response(200, json={"access_token": "ya29.test", "expires_in": 3600})
        return handler(request)

    http = httpx.Client(transport=httpx.MockTransport(route))
    tokens = ServiceAccountTokenSource(SERVICE_ACCOUNT, GooglePlayVerifier.SCOPE, http)
    return GooglePlayVerifier("com.example.app", tokens, http), calls


def play_reply(state="SUBSCRIPTION_STATE_ACTIVE", product="pro_monthly", expiry=20, account="abc", **extra):
    body = {
        "startTime": iso(-10),
        "subscriptionState": state,
        "lineItems": [{"productId": product, "expiryTime": iso(expiry)}],
        "externalAccountIdentifiers": {"obfuscatedExternalAccountId": account},
        **extra,
    }
    return body


def test_service_account_token_is_a_signed_assertion_and_is_cached():
    seen = []

    def handler(request):
        seen.append(request)
        return httpx.Response(200, json={"access_token": "tok", "expires_in": 3600})

    http = httpx.Client(transport=httpx.MockTransport(handler))
    source = ServiceAccountTokenSource(SERVICE_ACCOUNT, "scope-x", http)
    assert source.token() == "tok" and source.token() == "tok"
    assert len(seen) == 1, "token is cached"
    form = dict(x.split("=") for x in seen[0].content.decode().split("&"))
    claims = jwt.decode(
        form["assertion"], options={"verify_signature": False}, algorithms=["RS256"]
    )
    assert claims["iss"] == SERVICE_ACCOUNT["client_email"] and claims["scope"] == "scope-x"


def test_google_rejection_of_credentials_is_a_bad_gateway():
    http = httpx.Client(transport=httpx.MockTransport(lambda r: httpx.Response(401, json={})))
    with pytest.raises(BadGatewayError):
        ServiceAccountTokenSource(SERVICE_ACCOUNT, "s", http).token()


def test_load_service_account_validation(tmp_path):
    assert load_service_account("", "") is None
    assert load_service_account("", json.dumps(SERVICE_ACCOUNT))["project_id"] == "demo-project"
    f = tmp_path / "sa.json"
    f.write_text(json.dumps(SERVICE_ACCOUNT))
    assert load_service_account(str(f), "")["client_email"].startswith("svc@")
    with pytest.raises(ServiceUnavailableError):
        load_service_account("", "{not json")
    with pytest.raises(ServiceUnavailableError):
        load_service_account("", json.dumps({"client_email": "x"}))
    with pytest.raises(ServiceUnavailableError):
        load_service_account(str(tmp_path / "missing.json"), "")


# --------------------------------------------------------------------- Google Play
def test_play_active_subscription():
    seen = {}

    def handler(request):
        seen["url"] = str(request.url)
        seen["auth"] = request.headers["Authorization"]
        return httpx.Response(200, json=play_reply())

    verifier, _ = make_google(handler)
    result = verifier.verify("android", "pro_monthly", "token/with+odd=chars")
    assert result.state == "active" and result.platform == "android"
    assert result.store_transaction_id == "token/with+odd=chars"
    assert result.expires_at > datetime.now(timezone.utc) + timedelta(days=19)
    assert result.account_hint == "abc"
    assert "/applications/com.example.app/purchases/subscriptionsv2/tokens/token%2Fwith%2Bodd%3Dchars" in seen["url"]
    assert seen["auth"] == "Bearer ya29.test"


def test_play_cancelled_but_paid_keeps_access_until_expiry():
    verifier, _ = make_google(lambda r: httpx.Response(200, json=play_reply("SUBSCRIPTION_STATE_CANCELED")))
    result = verifier.verify("android", "pro_monthly", "t")
    assert result.state == "cancelled" and result.cancelled_at is not None
    assert result.expires_at > datetime.now(timezone.utc)


@pytest.mark.parametrize(
    "state",
    ["SUBSCRIPTION_STATE_EXPIRED", "SUBSCRIPTION_STATE_ON_HOLD", "SUBSCRIPTION_STATE_PAUSED", "SUBSCRIPTION_STATE_IN_GRACE_PERIOD"],
)
def test_play_states_without_reliable_paid_access_are_expired(state):
    verifier, _ = make_google(lambda r: httpx.Response(200, json=play_reply(state, expiry=5)))
    result = verifier.verify("android", "pro_monthly", "t")
    assert result.state == "expired"
    assert result.expires_at <= datetime.now(timezone.utc), "an expired row never ends in the future"
    assert result.starts_at < result.expires_at


def test_play_pending_purchase_is_not_recorded():
    verifier, _ = make_google(lambda r: httpx.Response(200, json=play_reply("SUBSCRIPTION_STATE_PENDING")))
    with pytest.raises(UnprocessableError) as err:
        verifier.verify("android", "pro_monthly", "t")
    assert err.value.code == "purchase_pending"


def test_play_product_mismatch_is_rejected():
    verifier, _ = make_google(lambda r: httpx.Response(200, json=play_reply(product="other_product")))
    with pytest.raises(UnprocessableError):
        verifier.verify("android", "pro_monthly", "t")


@pytest.mark.parametrize("status", [400, 404, 410])
def test_play_unknown_token_is_an_invalid_purchase(status):
    verifier, _ = make_google(lambda r: httpx.Response(status, json={}))
    with pytest.raises(UnprocessableError) as err:
        verifier.verify("android", "pro_monthly", "forged")
    assert err.value.code == "invalid_purchase"


def test_play_permission_problem_is_reported_as_unavailable_not_as_a_bad_purchase():
    verifier, _ = make_google(lambda r: httpx.Response(403, json={}))
    with pytest.raises(ServiceUnavailableError):
        verifier.verify("android", "pro_monthly", "t")
    verifier, _ = make_google(lambda r: httpx.Response(500, json={}))
    with pytest.raises(BadGatewayError):
        verifier.verify("android", "pro_monthly", "t")


def test_play_network_failure_is_a_bad_gateway():
    def boom(request):
        raise httpx.ConnectError("down")

    verifier, _ = make_google(boom)
    with pytest.raises(BadGatewayError):
        verifier.verify("android", "pro_monthly", "t")


def test_play_verifier_refuses_ios_purchases():
    verifier, _ = make_google(lambda r: httpx.Response(200, json=play_reply()))
    with pytest.raises(UnprocessableError):
        verifier.verify("ios", "pro_monthly", "t")


# --------------------------------------------------------------------- Apple
def jws(payload: dict) -> str:
    enc = lambda d: base64.urlsafe_b64encode(json.dumps(d).encode()).rstrip(b"=").decode()  # noqa: E731
    return f"{enc({'alg': 'ES256'})}.{enc(payload)}.sig"


def apple_tx(**over):
    base = {
        "transactionId": "2000000000002",
        "originalTransactionId": "2000000000001",
        "bundleId": "com.example.app",
        "productId": "pro_monthly_ios",
        "originalPurchaseDate": ms(-10),
        "purchaseDate": ms(-1),
        "expiresDate": ms(20),
        "appAccountToken": "11111111-1111-1111-1111-111111111111",
    }
    base.update(over)
    return base


def apple_reply(status=1, tx=None, renewal=None):
    last = {"originalTransactionId": "2000000000001", "status": status, "signedTransactionInfo": jws(tx or apple_tx())}
    if renewal is not None:
        last["signedRenewalInfo"] = jws(renewal)
    return {"environment": "Production", "bundleId": "com.example.app", "data": [{"lastTransactions": [last]}]}


def make_apple(handler, allow_sandbox=True):
    http = httpx.Client(transport=httpx.MockTransport(handler))
    return AppStoreVerifier(
        bundle_id="com.example.app", issuer_id="issuer-1", key_id="KEY1", private_key=APPLE_KEY,
        allow_sandbox=allow_sandbox, http=http,
    )


def test_apple_active_subscription_using_the_transaction_jws():
    seen = {}

    def handler(request):
        seen["url"] = str(request.url)
        seen["token"] = request.headers["Authorization"].split()[1]
        return httpx.Response(200, json=apple_reply())

    proof = jws({"transactionId": "2000000000002", "originalTransactionId": "2000000000001"})
    result = make_apple(handler).verify("ios", "pro_monthly_ios", proof)
    assert seen["url"] == "https://api.storekit.itunes.apple.com/inApps/v1/subscriptions/2000000000001"
    header = jwt.get_unverified_header(seen["token"])
    claims = jwt.decode(seen["token"], options={"verify_signature": False}, algorithms=["ES256"])
    assert header["kid"] == "KEY1" and header["alg"] == "ES256"
    assert claims["iss"] == "issuer-1" and claims["aud"] == "appstoreconnect-v1" and claims["bid"] == "com.example.app"
    assert claims["exp"] - claims["iat"] <= 1200
    assert result.state == "active"
    assert result.store_transaction_id == "2000000000001", "the original id is stable across renewals"
    assert result.account_hint == "11111111-1111-1111-1111-111111111111"


def test_apple_accepts_a_bare_transaction_id():
    seen = {}

    def handler(request):
        seen["url"] = str(request.url)
        return httpx.Response(200, json=apple_reply())

    make_apple(handler).verify("ios", "pro_monthly_ios", "2000000000002")
    assert seen["url"].endswith("/subscriptions/2000000000002")


def test_apple_rejects_proofs_it_cannot_use():
    verifier = make_apple(lambda r: httpx.Response(200, json=apple_reply()))
    for proof in ("MIIabc-a-base64-app-receipt==", "not.a.jws-ish", ""):
        with pytest.raises(UnprocessableError):
            verifier.verify("ios", "pro_monthly_ios", proof)


def test_apple_falls_back_to_sandbox_then_gives_up():
    hosts = []

    def sandbox_only(request):
        hosts.append(request.url.host)
        if "sandbox" in request.url.host:
            return httpx.Response(200, json=apple_reply())
        return httpx.Response(404, json={"errorCode": 4040010})

    assert make_apple(sandbox_only).verify("ios", "pro_monthly_ios", "1").state == "active"
    assert hosts == ["api.storekit.itunes.apple.com", "api.storekit-sandbox.itunes.apple.com"]

    with pytest.raises(UnprocessableError):
        make_apple(lambda r: httpx.Response(404, json={})).verify("ios", "pro_monthly_ios", "1")


def test_apple_sandbox_can_be_disabled():
    hosts = []

    def handler(request):
        hosts.append(request.url.host)
        return httpx.Response(404, json={})

    with pytest.raises(UnprocessableError):
        make_apple(handler, allow_sandbox=False).verify("ios", "pro_monthly_ios", "1")
    assert hosts == ["api.storekit.itunes.apple.com"]


def test_apple_states():
    def run(status, tx=None, renewal=None):
        return make_apple(lambda r: httpx.Response(200, json=apple_reply(status, tx, renewal))).verify(
            "ios", "pro_monthly_ios", "1"
        )

    assert run(1).state == "active"
    assert run(1, renewal={"autoRenewStatus": 0}).state == "cancelled"
    expired = run(2, tx=apple_tx(expiresDate=ms(-2)))
    assert expired.state == "expired" and expired.expires_at <= datetime.now(timezone.utc)
    assert run(3, tx=apple_tx(expiresDate=ms(-1))).state == "expired"  # billing retry: no paid access
    assert run(5, tx=apple_tx(revocationDate=ms(-3))).state == "expired"
    grace = run(4, tx=apple_tx(expiresDate=ms(-1)), renewal={"gracePeriodExpiresDate": ms(3)})
    assert grace.state == "active" and grace.expires_at > datetime.now(timezone.utc)
    assert run(4, tx=apple_tx(expiresDate=ms(-5)), renewal={"gracePeriodExpiresDate": ms(-1)}).state == "expired"


def test_apple_wrong_product_or_app_is_rejected():
    verifier = make_apple(lambda r: httpx.Response(200, json=apple_reply()))
    with pytest.raises(UnprocessableError):
        verifier.verify("ios", "some_other_product", "1")
    wrong_app = make_apple(lambda r: httpx.Response(200, json=apple_reply(tx=apple_tx(bundleId="com.evil.app"))))
    with pytest.raises(UnprocessableError):
        wrong_app.verify("ios", "pro_monthly_ios", "1")


def test_apple_credential_problems_are_reported_as_unavailable():
    with pytest.raises(ServiceUnavailableError):
        make_apple(lambda r: httpx.Response(401, json={})).verify("ios", "pro_monthly_ios", "1")
    with pytest.raises(BadGatewayError):
        make_apple(lambda r: httpx.Response(500, json={})).verify("ios", "pro_monthly_ios", "1")


def test_apple_verifier_refuses_android_purchases():
    with pytest.raises(UnprocessableError):
        make_apple(lambda r: httpx.Response(200, json=apple_reply())).verify("android", "x", "1")


# --------------------------------------------------------------------- composition / factory
def test_unconfigured_verifier_answers_501():
    with pytest.raises(NotImplementedFeatureError) as err:
        UnconfiguredPurchaseVerifier().verify("android", "p", "t")
    assert err.value.code == "purchase_verification_not_configured"


def test_composite_routes_by_platform_and_501s_for_a_store_without_credentials():
    class Fake:
        def verify(self, platform, product_id, proof):
            return "ok"

    composite = CompositePurchaseVerifier(android=Fake(), ios=None)
    assert composite.verify("android", "p", "t") == "ok"
    with pytest.raises(NotImplementedFeatureError):
        composite.verify("ios", "p", "t")


def test_factory_builds_only_the_stores_that_have_credentials():
    base = dict(supabase_url="https://x.supabase.co")
    assert isinstance(create_purchase_verifier(Settings(**base)), UnconfiguredPurchaseVerifier)

    android_only = create_purchase_verifier(
        Settings(**base, google_play_package_name="com.example.app", google_play_service_account_json=json.dumps(SERVICE_ACCOUNT))
    )
    assert isinstance(android_only, CompositePurchaseVerifier)
    assert isinstance(android_only._by_platform["android"], GooglePlayVerifier)
    assert android_only._by_platform["ios"] is None

    both = create_purchase_verifier(
        Settings(
            **base,
            google_play_package_name="com.example.app",
            google_play_service_account_json=json.dumps(SERVICE_ACCOUNT),
            apple_bundle_id="com.example.app",
            apple_issuer_id="i",
            apple_key_id="k",
            apple_private_key=APPLE_KEY.replace("\n", "\\n"),
        )
    )
    assert isinstance(both._by_platform["ios"], AppStoreVerifier)


def test_factory_survives_unreadable_credentials():
    settings = Settings(google_play_package_name="com.example.app", google_play_service_account_json="{broken")
    assert isinstance(create_purchase_verifier(settings), UnconfiguredPurchaseVerifier)
    assert time.time() > 0
