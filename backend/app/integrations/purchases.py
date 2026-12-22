"""In-app purchase verification against the stores (Google Play, Apple App Store).

The mobile app only forwards what the store gave it (a Play purchase token, or an
App Store transaction). The store's own servers are then asked what that really is,
using credentials that exist only on this backend. Nothing the client says about
success, product or validity is trusted: the product, state, validity window and the
account the purchase was made for all come from the store's reply.

A store whose credentials are not configured answers 501 and creates nothing.
"""

import base64
import json
import logging
import time
from dataclasses import dataclass
from datetime import datetime, timedelta, timezone
from typing import Any, Literal, Protocol
from urllib.parse import quote

import httpx
import jwt

from app.config import Settings
from app.core.exceptions import (
    BadGatewayError,
    NotImplementedFeatureError,
    ServiceUnavailableError,
    UnprocessableError,
)
from app.integrations.google_auth import ServiceAccountTokenSource, load_service_account

logger = logging.getLogger(__name__)

SubscriptionState = Literal["active", "cancelled", "expired"]


@dataclass(frozen=True)
class VerifiedPurchase:
    platform: str
    product_id: str
    store_transaction_id: str
    starts_at: datetime
    expires_at: datetime
    state: SubscriptionState = "active"
    cancelled_at: datetime | None = None
    # The app-account id the purchase was tagged with (we tag it with the user id).
    account_hint: str | None = None


class PurchaseVerifier(Protocol):
    def verify(self, platform: str, product_id: str, proof: str) -> VerifiedPurchase:
        """Validate `proof` with the store and return the verified purchase."""
        ...


_NOT_CONFIGURED = "In-app purchase verification is not configured yet."


class UnconfiguredPurchaseVerifier:
    def configured_platforms(self) -> frozenset[str]:
        return frozenset()

    def verify(self, platform: str, product_id: str, proof: str) -> VerifiedPurchase:
        raise NotImplementedFeatureError(_NOT_CONFIGURED, code="purchase_verification_not_configured")


def _invalid(message: str = "The store did not recognise this purchase.") -> UnprocessableError:
    return UnprocessableError(message, code="invalid_purchase")


def _parse_time(value: str) -> datetime:
    return datetime.fromisoformat(value.replace("Z", "+00:00")).astimezone(timezone.utc)


def _ms(value: Any) -> datetime:
    return datetime.fromtimestamp(int(value) / 1000, tz=timezone.utc)


def _safe_start(start: datetime, expires: datetime) -> datetime:
    """The database requires expires_at > starts_at."""
    return start if start < expires else expires - timedelta(seconds=1)


# ============================================================ Google Play
class GooglePlayVerifier:
    """Google Play Developer API, `purchases.subscriptionsv2.get`."""

    API = "https://androidpublisher.googleapis.com/androidpublisher/v3"
    SCOPE = "https://www.googleapis.com/auth/androidpublisher"

    def __init__(
        self, package_name: str, tokens: ServiceAccountTokenSource, http: httpx.Client | None = None
    ) -> None:
        self._package = package_name
        self._tokens = tokens
        self._http = http or httpx.Client(timeout=10.0)

    def verify(self, platform: str, product_id: str, proof: str) -> VerifiedPurchase:
        if platform != "android":
            raise _invalid("This purchase is not an Android purchase.")
        try:
            response = self._http.get(
                f"{self.API}/applications/{self._package}/purchases/subscriptionsv2/tokens/{quote(proof, safe='')}",
                headers={"Authorization": f"Bearer {self._tokens.token()}"},
            )
        except httpx.HTTPError as exc:
            raise BadGatewayError("Could not reach Google Play.", code="store_unreachable") from exc
        if response.status_code in (400, 404, 410):
            raise _invalid()
        if response.status_code in (401, 403):
            logger.error("Google Play rejected the backend's credentials/permissions (%s)", response.status_code)
            raise ServiceUnavailableError(
                "Purchase verification is temporarily unavailable.", code="purchase_verifier_misconfigured"
            )
        if response.status_code != 200:
            logger.error("Google Play verification failed with HTTP %s", response.status_code)
            raise BadGatewayError("Google Play could not verify this purchase.", code="store_error")
        return self.parse(response.json(), product_id, proof)

    @staticmethod
    def parse(data: dict[str, Any], product_id: str, token: str) -> VerifiedPurchase:
        items = [i for i in data.get("lineItems", []) if i.get("productId") == product_id]
        if not items:
            raise _invalid("This purchase is for a different product.")
        expires = _parse_time(items[0]["expiryTime"])
        started = _parse_time(data["startTime"]) if data.get("startTime") else expires - timedelta(days=1)
        st = data.get("subscriptionState", "")
        now = datetime.now(timezone.utc)
        cancelled_at: datetime | None = None
        if st == "SUBSCRIPTION_STATE_PENDING":
            raise UnprocessableError("This purchase is still pending payment.", code="purchase_pending")
        if st == "SUBSCRIPTION_STATE_ACTIVE":
            state: SubscriptionState = "active"
        elif st == "SUBSCRIPTION_STATE_CANCELED":  # cancelled, but paid access runs to expiry
            state = "cancelled"
            ctx = data.get("canceledStateContext", {}).get("userInitiatedCancellation", {})
            cancelled_at = _parse_time(ctx["cancelTime"]) if ctx.get("cancelTime") else now
        else:
            # Expired, on hold, paused, in grace (no reliable end date in v2): no access is granted.
            state = "expired"
        if state == "expired" and expires > now:
            expires = now  # never leave an "expired" row with a future end
        return VerifiedPurchase(
            platform="android",
            product_id=product_id,
            store_transaction_id=token,
            starts_at=_safe_start(started, expires),
            expires_at=expires,
            state=state,
            cancelled_at=cancelled_at,
            account_hint=data.get("externalAccountIdentifiers", {}).get("obfuscatedExternalAccountId"),
        )


# ============================================================ Apple
def _jws_payload(jws: str) -> dict[str, Any]:
    """Decode a JWS payload WITHOUT trusting it. Only used on data fetched straight
    from Apple over TLS, or to pick a transaction id that Apple is then asked about."""
    try:
        segment = jws.split(".")[1]
        return json.loads(base64.urlsafe_b64decode(segment + "=" * (-len(segment) % 4)))
    except (IndexError, ValueError):
        raise _invalid("The App Store transaction could not be read.") from None


class AppStoreVerifier:
    """App Store Server API, `Get All Subscription Statuses`."""

    PRODUCTION = "https://api.storekit.itunes.apple.com"
    SANDBOX = "https://api.storekit-sandbox.itunes.apple.com"

    def __init__(
        self,
        *,
        bundle_id: str,
        issuer_id: str,
        key_id: str,
        private_key: str,
        allow_sandbox: bool = True,
        http: httpx.Client | None = None,
    ) -> None:
        self._bundle = bundle_id
        self._issuer = issuer_id
        self._key_id = key_id
        self._key = private_key
        self._allow_sandbox = allow_sandbox
        self._http = http or httpx.Client(timeout=10.0)

    def _auth_token(self) -> str:
        now = int(time.time())
        return jwt.encode(
            {"iss": self._issuer, "iat": now, "exp": now + 600, "aud": "appstoreconnect-v1", "bid": self._bundle},
            self._key,
            algorithm="ES256",
            headers={"kid": self._key_id},
        )

    def verify(self, platform: str, product_id: str, proof: str) -> VerifiedPurchase:
        if platform != "ios":
            raise _invalid("This purchase is not an iOS purchase.")
        transaction_id = self._transaction_id(proof)
        hosts = [self.PRODUCTION] + ([self.SANDBOX] if self._allow_sandbox else [])
        for host in hosts:
            try:
                response = self._http.get(
                    f"{host}/inApps/v1/subscriptions/{transaction_id}",
                    headers={"Authorization": f"Bearer {self._auth_token()}"},
                )
            except httpx.HTTPError as exc:
                raise BadGatewayError("Could not reach the App Store.", code="store_unreachable") from exc
            if response.status_code == 404:
                continue  # not in this environment (or unknown): try sandbox, then give up
            if response.status_code in (401, 403):
                logger.error("App Store rejected the backend's credentials (%s)", response.status_code)
                raise ServiceUnavailableError(
                    "Purchase verification is temporarily unavailable.", code="purchase_verifier_misconfigured"
                )
            if response.status_code != 200:
                logger.error("App Store verification failed with HTTP %s", response.status_code)
                raise BadGatewayError("The App Store could not verify this purchase.", code="store_error")
            return self.parse(response.json(), product_id, self._bundle)
        raise _invalid()

    @staticmethod
    def _transaction_id(proof: str) -> str:
        proof = proof.strip()
        if proof.isdigit():
            return proof
        if proof.count(".") == 2:
            payload = _jws_payload(proof)
            found = payload.get("originalTransactionId") or payload.get("transactionId")
            if found and str(found).isdigit():
                return str(found)
        # A base64 app receipt (StoreKit 1) is not supported: Apple deprecated server-side receipt lookup.
        raise _invalid("Unsupported App Store purchase proof.")

    @staticmethod
    def parse(data: dict[str, Any], product_id: str, bundle_id: str) -> VerifiedPurchase:
        now = datetime.now(timezone.utc)
        for group in data.get("data", []):
            for last in group.get("lastTransactions", []):
                tx = _jws_payload(last["signedTransactionInfo"])
                if tx.get("productId") != product_id:
                    continue
                if tx.get("bundleId") != bundle_id:
                    raise _invalid("This purchase belongs to a different app.")
                renewal = _jws_payload(last["signedRenewalInfo"]) if last.get("signedRenewalInfo") else {}
                expires = _ms(tx["expiresDate"])
                started = _ms(tx.get("originalPurchaseDate", tx["purchaseDate"]))
                status = last.get("status")
                cancelled_at: datetime | None = None
                if tx.get("revocationDate"):
                    state: SubscriptionState = "expired"
                    expires = min(expires, _ms(tx["revocationDate"]))
                elif status == 1:
                    state = "active"
                    if renewal.get("autoRenewStatus") == 0:  # will not renew; paid access runs to expiry
                        state = "cancelled"
                        cancelled_at = now
                elif status == 4 and renewal.get("gracePeriodExpiresDate") and _ms(renewal["gracePeriodExpiresDate"]) > now:
                    state = "active"  # billing grace period: access continues until it ends
                    expires = _ms(renewal["gracePeriodExpiresDate"])
                else:
                    state = "expired"  # expired, billing retry, revoked
                if state == "expired" and expires > now:
                    expires = now
                return VerifiedPurchase(
                    platform="ios",
                    product_id=product_id,
                    store_transaction_id=str(tx.get("originalTransactionId") or tx["transactionId"]),
                    starts_at=_safe_start(started, expires),
                    expires_at=expires,
                    state=state,
                    cancelled_at=cancelled_at,
                    account_hint=tx.get("appAccountToken"),
                )
        raise _invalid("This purchase is for a different product.")


# ============================================================ composition
class CompositePurchaseVerifier:
    def __init__(self, android: PurchaseVerifier | None, ios: PurchaseVerifier | None) -> None:
        self._by_platform = {"android": android, "ios": ios}

    def configured_platforms(self) -> frozenset[str]:
        """The stores whose credentials are configured (reported to the admin Revenue page)."""
        return frozenset(p for p, v in self._by_platform.items() if v is not None)

    def verify(self, platform: str, product_id: str, proof: str) -> VerifiedPurchase:
        verifier = self._by_platform.get(platform)
        if verifier is None:
            raise NotImplementedFeatureError(_NOT_CONFIGURED, code="purchase_verification_not_configured")
        return verifier.verify(platform, product_id, proof)


def create_purchase_verifier(settings: Settings) -> PurchaseVerifier:
    android: PurchaseVerifier | None = None
    try:
        info = load_service_account(
            settings.google_play_service_account_file, settings.google_play_service_account_json.get_secret_value()
        )
    except ServiceUnavailableError as exc:
        # Bad credentials must not stop the API from booting; Android purchases stay unverified (501).
        logger.error("Google Play verification disabled: %s", exc.message)
        info = None
    if info and settings.google_play_package_name:
        android = GooglePlayVerifier(
            settings.google_play_package_name, ServiceAccountTokenSource(info, GooglePlayVerifier.SCOPE)
        )

    ios: PurchaseVerifier | None = None
    key = settings.apple_private_key.get_secret_value().replace("\\n", "\n").strip()
    if not key and settings.apple_private_key_file:
        try:
            with open(settings.apple_private_key_file) as handle:
                key = handle.read()
        except OSError:
            logger.error("App Store verification disabled: the Apple private key file could not be read.")
    if key and settings.apple_bundle_id and settings.apple_issuer_id and settings.apple_key_id:
        ios = AppStoreVerifier(
            bundle_id=settings.apple_bundle_id,
            issuer_id=settings.apple_issuer_id,
            key_id=settings.apple_key_id,
            private_key=key,
            allow_sandbox=settings.apple_allow_sandbox,
        )

    if android is None and ios is None:
        return UnconfiguredPurchaseVerifier()
    return CompositePurchaseVerifier(android, ios)
