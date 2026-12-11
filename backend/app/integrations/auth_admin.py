"""Supabase Auth operations only the server may perform.

Used by account deletion: the customer's password is re-checked first (so a stolen access
token alone cannot erase an account) and the auth user is then removed, which cascades to the
profile and everything owned by it (see docs/DATABASE.md).

The service-role key is used only here, only after the calling endpoint has authenticated the
user, and never leaves the server.
"""

import logging
from typing import Protocol
from uuid import UUID

import httpx

from app.config import Settings
from app.core.exceptions import BadGatewayError, ServiceUnavailableError

logger = logging.getLogger(__name__)


class AuthAdminClient(Protocol):
    def verify_password(self, email: str, password: str) -> bool:
        """True when [email]/[password] are a valid Supabase Auth login."""
        ...

    def delete_user(self, user_id: UUID) -> None:
        """Permanently delete the auth user (idempotent: a missing user is not an error)."""
        ...


class UnconfiguredAuthAdmin:
    """Used when SUPABASE_URL / SUPABASE_ANON_KEY / SUPABASE_SERVICE_ROLE_KEY are missing."""

    def _fail(self) -> ServiceUnavailableError:
        return ServiceUnavailableError("Account management is not configured.", code="auth_admin_not_configured")

    def verify_password(self, email: str, password: str) -> bool:
        raise self._fail()

    def delete_user(self, user_id: UUID) -> None:
        raise self._fail()


class SupabaseAuthAdmin:
    def __init__(
        self, base_url: str, anon_key: str, service_key: str, timeout: float = 10.0, transport_client: httpx.Client | None = None
    ) -> None:
        self._api = f"{base_url.rstrip('/')}/auth/v1"
        self._anon_key = anon_key
        self._service_key = service_key
        self._http = transport_client or httpx.Client(timeout=timeout)

    def close(self) -> None:
        self._http.close()

    def verify_password(self, email: str, password: str) -> bool:
        try:
            response = self._http.post(
                f"{self._api}/token",
                params={"grant_type": "password"},
                headers={"apikey": self._anon_key},
                json={"email": email, "password": password},
            )
        except httpx.HTTPError as exc:
            logger.error("Auth request failed: %s", type(exc).__name__)
            raise BadGatewayError("The sign-in service is unavailable.", code="auth_error") from None
        if response.status_code == 200:
            return True
        if response.status_code in (400, 401, 422):  # invalid_credentials / email_not_confirmed
            return False
        # Never log the response body: it can echo request fields.
        logger.error("Auth password check returned %s", response.status_code)
        raise BadGatewayError("The sign-in service request failed.", code="auth_error")

    def delete_user(self, user_id: UUID) -> None:
        try:
            response = self._http.request(
                "DELETE",
                f"{self._api}/admin/users/{user_id}",
                headers={"apikey": self._service_key, "Authorization": f"Bearer {self._service_key}"},
                json={"should_soft_delete": False},
            )
        except httpx.HTTPError as exc:
            logger.error("Auth admin request failed: %s", type(exc).__name__)
            raise BadGatewayError("The account service is unavailable.", code="auth_error") from None
        if response.status_code in (200, 204, 404):
            return
        logger.error("Auth admin delete returned %s", response.status_code)
        raise BadGatewayError("The account could not be deleted. Please try again.", code="auth_error")


def create_auth_admin(settings: Settings) -> AuthAdminClient:
    anon = settings.supabase_anon_key
    service = settings.supabase_service_role_key.get_secret_value()
    if not settings.supabase_url or not anon or not service:
        logger.warning("Supabase Auth admin is not configured; account deletion is unavailable.")
        return UnconfiguredAuthAdmin()
    return SupabaseAuthAdmin(settings.supabase_url, anon, service)
