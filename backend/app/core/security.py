"""Verification of Supabase-issued access tokens.

FastAPI never issues tokens or stores credentials: sign-up, login and refresh are
handled by Supabase Auth. This module only *verifies* the access token the client
presents, locally (no network call per request):

* HS256 projects  -> signature checked with SUPABASE_JWT_SECRET
* asymmetric keys -> signature checked against the project's JWKS endpoint

The token proves identity only. Role and account status are always read from the
`profiles` table (see app/api/deps.py), never trusted from token claims.
"""

import logging
from dataclasses import dataclass
from datetime import datetime, timezone
from typing import Any
from uuid import UUID

import jwt
from jwt import PyJWKClient

from app.config import Settings
from app.core.exceptions import ServiceUnavailableError, UnauthorizedError

logger = logging.getLogger(__name__)

_ASYMMETRIC_ALGS = ("ES256", "RS256")


@dataclass(frozen=True)
class TokenClaims:
    user_id: UUID
    email: str | None
    expires_at: datetime
    raw: dict[str, Any]


class TokenVerifier:
    def __init__(self, settings: Settings) -> None:
        self._secret = settings.supabase_jwt_secret.get_secret_value()
        self._audience = settings.supabase_jwt_audience
        self._issuer = settings.jwt_issuer or None
        self._jwks = (
            PyJWKClient(settings.jwks_url, cache_keys=True, timeout=5) if settings.jwks_url else None
        )

    def verify(self, token: str) -> TokenClaims:
        try:
            alg = jwt.get_unverified_header(token).get("alg")
        except jwt.InvalidTokenError:
            raise UnauthorizedError("Invalid access token.", code="invalid_token") from None

        key, algorithms = self._key_for(alg, token)
        try:
            payload = jwt.decode(
                token,
                key,
                algorithms=algorithms,
                audience=self._audience,
                issuer=self._issuer,
                leeway=10,
                options={"require": ["exp", "sub", "aud"], "verify_iss": self._issuer is not None},
            )
        except jwt.ExpiredSignatureError:
            raise UnauthorizedError("The access token has expired.", code="token_expired") from None
        except jwt.InvalidTokenError:
            raise UnauthorizedError("Invalid access token.", code="invalid_token") from None

        # Reject anon / service-role keys and anything that is not a signed-in user.
        if payload.get("role") != "authenticated":
            raise UnauthorizedError("Invalid access token.", code="invalid_token")
        try:
            user_id = UUID(str(payload["sub"]))
        except ValueError:
            raise UnauthorizedError("Invalid access token.", code="invalid_token") from None

        return TokenClaims(
            user_id=user_id,
            email=payload.get("email"),
            expires_at=datetime.fromtimestamp(payload["exp"], tz=timezone.utc),
            raw=payload,
        )

    def _key_for(self, alg: str | None, token: str) -> tuple[Any, list[str]]:
        if alg == "HS256":
            if not self._secret:
                raise UnauthorizedError("Invalid access token.", code="invalid_token")
            return self._secret, ["HS256"]
        if alg in _ASYMMETRIC_ALGS:
            if self._jwks is None:
                raise ServiceUnavailableError(
                    "Token verification is not configured.", code="auth_not_configured"
                )
            try:
                return self._jwks.get_signing_key_from_jwt(token).key, [alg]
            except jwt.PyJWKClientConnectionError as exc:
                logger.error("Could not fetch JWKS: %s", exc)
                raise ServiceUnavailableError(
                    "Token verification is temporarily unavailable.", code="auth_unavailable"
                ) from None
            except jwt.PyJWTError:
                raise UnauthorizedError("Invalid access token.", code="invalid_token") from None
        # "none" and any other algorithm are never accepted.
        raise UnauthorizedError("Invalid access token.", code="invalid_token")

    @property
    def configured(self) -> bool:
        return bool(self._secret) or self._jwks is not None
