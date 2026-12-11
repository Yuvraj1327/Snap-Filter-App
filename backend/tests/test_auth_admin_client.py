"""The real Supabase Auth admin client, exercised against a stubbed HTTP transport.

The endpoint tests use a fake client, so these make sure the actual HTTP requests are well formed
(this caught `Client.delete()` not accepting a JSON body).
"""

import json
from uuid import uuid4

import httpx
import pytest

from app.core.exceptions import BadGatewayError
from app.integrations.auth_admin import SupabaseAuthAdmin


def _client(handler) -> SupabaseAuthAdmin:
    return SupabaseAuthAdmin(
        "https://proj.example", "anon-key", "service-key",
        transport_client=httpx.Client(transport=httpx.MockTransport(handler)),
    )


def test_verify_password_posts_credentials_with_the_anon_key() -> None:
    seen = {}

    def handler(request: httpx.Request) -> httpx.Response:
        seen.update(url=str(request.url), key=request.headers["apikey"], body=json.loads(request.content))
        return httpx.Response(200, json={"access_token": "x"})

    assert _client(handler).verify_password("a@b.test", "pw") is True
    assert seen["url"] == "https://proj.example/auth/v1/token?grant_type=password"
    assert seen["key"] == "anon-key"
    assert seen["body"] == {"email": "a@b.test", "password": "pw"}


@pytest.mark.parametrize("status", [400, 401, 422])
def test_verify_password_false_for_rejected_credentials(status: int) -> None:
    assert _client(lambda r: httpx.Response(status, json={"msg": "no"})).verify_password("a@b.test", "pw") is False


def test_verify_password_other_failures_are_bad_gateway() -> None:
    with pytest.raises(BadGatewayError):
        _client(lambda r: httpx.Response(500)).verify_password("a@b.test", "pw")


def test_delete_user_sends_a_hard_delete_with_the_service_key() -> None:
    uid = uuid4()
    seen = {}

    def handler(request: httpx.Request) -> httpx.Response:
        seen.update(method=request.method, url=str(request.url), auth=request.headers["authorization"],
                    body=json.loads(request.content))
        return httpx.Response(200, json={})

    _client(handler).delete_user(uid)
    assert seen == {"method": "DELETE", "url": f"https://proj.example/auth/v1/admin/users/{uid}",
                    "auth": "Bearer service-key", "body": {"should_soft_delete": False}}


def test_delete_user_missing_user_is_success_and_errors_are_bad_gateway() -> None:
    _client(lambda r: httpx.Response(404)).delete_user(uuid4())
    with pytest.raises(BadGatewayError):
        _client(lambda r: httpx.Response(500)).delete_user(uuid4())
