"""Push notification providers.

`none`: no provider; the admin "send" workflow refuses with 503
`push_provider_not_configured` instead of pretending messages were delivered.

`fcm`: Firebase Cloud Messaging HTTP v1. Android tokens go straight to FCM; iOS tokens
are FCM registration tokens that Firebase relays through APNs (the APNs auth key must be
uploaded in the Firebase console). A message counts as sent only when FCM accepts it.

Messages are sent one request each (HTTP v1 has no batch call); the notification
service already works in batches of 200 recipients.
"""

import logging
from dataclasses import dataclass, field
from typing import Protocol, Sequence

import httpx

from app.config import Settings
from app.core.exceptions import ServiceUnavailableError
from app.integrations.google_auth import ServiceAccountTokenSource, load_service_account

logger = logging.getLogger(__name__)

# PushResult.error value meaning "this token is dead; stop using it".
TOKEN_INVALID = "token_invalid"


@dataclass(frozen=True)
class PushMessage:
    token: str
    platform: str  # 'android' | 'ios'
    title: str
    body: str
    data: dict[str, str] = field(default_factory=dict)


@dataclass(frozen=True)
class PushResult:
    token: str
    success: bool
    error: str | None = None


class PushProvider(Protocol):
    def send(self, messages: Sequence[PushMessage]) -> list[PushResult]:
        """Send each message; must return one result per message, in order."""
        ...


class FcmPushProvider:
    SCOPE = "https://www.googleapis.com/auth/firebase.messaging"

    def __init__(self, project_id: str, tokens: ServiceAccountTokenSource, http: httpx.Client | None = None) -> None:
        self._url = f"https://fcm.googleapis.com/v1/projects/{project_id}/messages:send"
        self._tokens = tokens
        self._http = http or httpx.Client(timeout=10.0)

    def send(self, messages: Sequence[PushMessage]) -> list[PushResult]:
        results: list[PushResult] = []
        for m in messages:
            results.append(self._send_one(m))
        return results

    def _send_one(self, m: PushMessage) -> PushResult:
        payload: dict = {
            "message": {
                "token": m.token,
                "notification": {"title": m.title, "body": m.body},
                "data": m.data,
                "android": {"priority": "high"},
            }
        }
        try:
            response = self._http.post(
                self._url, json=payload, headers={"Authorization": f"Bearer {self._tokens.token()}"}
            )
        except httpx.HTTPError as exc:
            return PushResult(m.token, False, f"FCM unreachable: {type(exc).__name__}")
        except Exception as exc:  # auth failures (bad credentials) must fail the message, not the batch
            logger.error("FCM authorisation failed: %s", exc)
            return PushResult(m.token, False, "FCM authorisation failed")
        if response.status_code == 200:
            return PushResult(m.token, True)
        status = ""
        try:
            status = response.json().get("error", {}).get("status", "")
        except ValueError:
            pass
        if response.status_code == 404 or status == "UNREGISTERED":
            # App uninstalled or token rotated: the token will never work again.
            return PushResult(m.token, False, TOKEN_INVALID)
        return PushResult(m.token, False, f"FCM error {response.status_code} {status}".strip())


def create_push_provider(settings: Settings) -> PushProvider | None:
    if settings.push_provider != "fcm":
        return None
    try:
        info = load_service_account(
            settings.fcm_service_account_file, settings.fcm_service_account_json.get_secret_value()
        )
    except ServiceUnavailableError as exc:
        logger.error("FCM disabled: %s", exc.message)
        return None
    if info is None:
        logger.error("PUSH_PROVIDER=fcm but no Firebase service-account credentials are set; push is disabled.")
        return None
    tokens = ServiceAccountTokenSource(info, FcmPushProvider.SCOPE)
    project = settings.fcm_project_id or tokens.project_id
    if not project:
        logger.error("FCM disabled: no project id (set FCM_PROJECT_ID or use a service-account JSON with project_id).")
        return None
    return FcmPushProvider(project, tokens)
