import logging

import httpx

from app.core.logging import configure_logging


def test_outbound_request_urls_are_never_logged(caplog):
    """httpx logs full URLs at INFO; they can contain purchase tokens."""
    configure_logging("DEBUG")
    secret = "PURCHASE-TOKEN-SECRET-123"
    transport = httpx.MockTransport(lambda request: httpx.Response(200, json={}))
    with caplog.at_level(logging.DEBUG):
        with httpx.Client(transport=transport) as client:
            client.get(f"https://androidpublisher.example.test/tokens/{secret}")
    assert secret not in caplog.text
    assert logging.getLogger("httpx").getEffectiveLevel() >= logging.WARNING
