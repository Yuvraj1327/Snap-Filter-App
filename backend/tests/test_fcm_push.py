import json

import httpx
import pytest

from app.config import Settings
from app.integrations.google_auth import ServiceAccountTokenSource
from app.integrations.push import TOKEN_INVALID, FcmPushProvider, PushMessage, create_push_provider
from tests.test_purchase_verifiers import SERVICE_ACCOUNT


def provider(handler):
    def route(request):
        if request.url.host == "oauth2.googleapis.com":
            return httpx.Response(200, json={"access_token": "ya29.fcm", "expires_in": 3600})
        return handler(request)

    http = httpx.Client(transport=httpx.MockTransport(route))
    return FcmPushProvider("demo-project", ServiceAccountTokenSource(SERVICE_ACCOUNT, FcmPushProvider.SCOPE, http), http)


MSG = PushMessage("tok-1", "android", "Hello", "World", {"notification_id": "n1", "type": "notification"})


def test_sends_a_v1_message_with_data_for_tap_navigation():
    seen = {}

    def handler(request):
        seen["url"] = str(request.url)
        seen["auth"] = request.headers["Authorization"]
        seen["body"] = json.loads(request.content)
        return httpx.Response(200, json={"name": "projects/demo-project/messages/1"})

    results = provider(handler).send([MSG])
    assert results[0].success is True
    assert seen["url"] == "https://fcm.googleapis.com/v1/projects/demo-project/messages:send"
    assert seen["auth"] == "Bearer ya29.fcm"
    message = seen["body"]["message"]
    assert message["token"] == "tok-1"
    assert message["notification"] == {"title": "Hello", "body": "World"}
    assert message["data"] == {"notification_id": "n1", "type": "notification"}


def test_unregistered_tokens_are_flagged_so_they_can_be_removed():
    def handler(request):
        return httpx.Response(404, json={"error": {"status": "NOT_FOUND", "details": [{"errorCode": "UNREGISTERED"}]}})

    result = provider(handler).send([MSG])[0]
    assert (result.success, result.error) == (False, TOKEN_INVALID)


def test_other_failures_are_reported_as_failures_without_dropping_the_token():
    result = provider(lambda r: httpx.Response(400, json={"error": {"status": "INVALID_ARGUMENT"}})).send([MSG])[0]
    assert result.success is False and result.error != TOKEN_INVALID
    result = provider(lambda r: httpx.Response(503, json={"error": {"status": "UNAVAILABLE"}})).send([MSG])[0]
    assert result.success is False and "503" in result.error


def test_one_failure_does_not_affect_the_rest_of_the_batch():
    def handler(request):
        token = json.loads(request.content)["message"]["token"]
        return httpx.Response(200, json={}) if token == "good" else httpx.Response(404, json={"error": {"status": "UNREGISTERED"}})

    msgs = [PushMessage("good", "ios", "t", "b"), PushMessage("bad", "ios", "t", "b"), PushMessage("good", "ios", "t", "b")]
    assert [r.success for r in provider(handler).send(msgs)] == [True, False, True]


def test_network_error_is_a_failed_result_not_an_exception():
    def boom(request):
        raise httpx.ConnectError("down")

    assert provider(boom).send([MSG])[0].success is False


def test_factory_returns_none_unless_fcm_is_fully_configured():
    assert create_push_provider(Settings()) is None
    assert create_push_provider(Settings(push_provider="fcm")) is None  # no credentials: stays disabled, never fakes
    assert create_push_provider(Settings(push_provider="fcm", fcm_service_account_json="{bad")) is None
    ok = create_push_provider(Settings(push_provider="fcm", fcm_service_account_json=json.dumps(SERVICE_ACCOUNT)))
    assert isinstance(ok, FcmPushProvider)
    assert "demo-project" in ok._url


@pytest.mark.parametrize("project", ["", "override-project"])
def test_project_id_override(project):
    ok = create_push_provider(
        Settings(push_provider="fcm", fcm_service_account_json=json.dumps(SERVICE_ACCOUNT), fcm_project_id=project)
    )
    assert (project or "demo-project") in ok._url
