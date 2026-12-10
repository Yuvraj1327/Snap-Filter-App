"""OAuth access tokens for a Google service account (no Google SDK needed).

Used for the Google Play Developer API (purchase verification) and Firebase
Cloud Messaging. Builds the RS256 JWT-bearer assertion with PyJWT and exchanges
it at Google's token endpoint. Tokens are cached until shortly before expiry.
"""

import json
import threading
import time
from pathlib import Path
from typing import Any

import httpx
import jwt

from app.core.exceptions import BadGatewayError, ServiceUnavailableError

TOKEN_URL = "https://oauth2.googleapis.com/token"


def load_service_account(file_path: str, json_text: str) -> dict[str, Any] | None:
    """Service-account info from inline JSON or a file; None when neither is set."""
    raw = json_text.strip()
    if not raw and file_path:
        try:
            raw = Path(file_path).read_text()
        except OSError as exc:
            raise ServiceUnavailableError(
                "The service-account file could not be read.", code="service_account_unreadable"
            ) from exc
    if not raw:
        return None
    try:
        info = json.loads(raw)
        info["client_email"], info["private_key"]  # noqa: B018  (presence check)
    except (ValueError, KeyError, TypeError) as exc:
        raise ServiceUnavailableError(
            "The service-account credentials are not valid JSON with client_email and private_key.",
            code="service_account_invalid",
        ) from exc
    return info


class ServiceAccountTokenSource:
    def __init__(self, info: dict[str, Any], scope: str, http: httpx.Client | None = None) -> None:
        self._info = info
        self._scope = scope
        self._http = http or httpx.Client(timeout=10.0)
        self._lock = threading.Lock()
        self._token: str | None = None
        self._expires_at = 0.0

    @property
    def project_id(self) -> str:
        return str(self._info.get("project_id", ""))

    def token(self) -> str:
        with self._lock:
            if self._token and time.time() < self._expires_at - 60:
                return self._token
            now = int(time.time())
            assertion = jwt.encode(
                {
                    "iss": self._info["client_email"],
                    "scope": self._scope,
                    "aud": self._info.get("token_uri", TOKEN_URL),
                    "iat": now,
                    "exp": now + 3600,
                },
                self._info["private_key"],
                algorithm="RS256",
            )
            try:
                response = self._http.post(
                    self._info.get("token_uri", TOKEN_URL),
                    data={"grant_type": "urn:ietf:params:oauth:grant-type:jwt-bearer", "assertion": assertion},
                )
            except httpx.HTTPError as exc:
                raise BadGatewayError("Could not reach Google to authorise.", code="google_auth_unreachable") from exc
            if response.status_code != 200:
                raise BadGatewayError("Google rejected the service-account credentials.", code="google_auth_failed")
            body = response.json()
            self._token = body["access_token"]
            self._expires_at = time.time() + int(body.get("expires_in", 3600))
            return self._token
