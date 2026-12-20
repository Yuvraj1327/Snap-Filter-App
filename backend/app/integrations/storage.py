"""Supabase Storage access (private buckets, signed URLs).

The backend uses the service-role key here, but ONLY after the calling endpoint
has verified the user's permission (customers: active filters only; admins:
`require_admin`). The key never leaves the server; clients only ever receive
short-lived signed URLs. Captured user photos are never stored here.
"""

import logging
from dataclasses import dataclass
from typing import Protocol
from urllib.parse import parse_qs, quote, urlparse

import httpx

from app.config import Settings
from app.core.exceptions import BadGatewayError, ServiceUnavailableError

logger = logging.getLogger(__name__)


@dataclass(frozen=True)
class SignedUpload:
    path: str
    upload_url: str
    token: str


class StorageClient(Protocol):
    def sign_download(self, bucket: str, path: str, expires_in: int) -> str: ...

    def sign_downloads(self, bucket: str, paths: list[str], expires_in: int) -> dict[str, str | None]: ...

    def create_upload_url(self, bucket: str, path: str) -> SignedUpload: ...

    def exists(self, bucket: str, path: str) -> bool: ...

    def remove(self, bucket: str, paths: list[str]) -> None: ...

    def upload(self, bucket: str, path: str, data: bytes, content_type: str) -> None: ...

    def download(self, bucket: str, path: str) -> bytes: ...


class UnconfiguredStorage:
    """Used when SUPABASE_URL / SUPABASE_SERVICE_ROLE_KEY are missing."""

    def _fail(self) -> ServiceUnavailableError:
        return ServiceUnavailableError("File storage is not configured.", code="storage_not_configured")

    def sign_download(self, bucket: str, path: str, expires_in: int) -> str:
        raise self._fail()

    def sign_downloads(self, bucket: str, paths: list[str], expires_in: int) -> dict[str, str | None]:
        raise self._fail()

    def create_upload_url(self, bucket: str, path: str) -> SignedUpload:
        raise self._fail()

    def exists(self, bucket: str, path: str) -> bool:
        raise self._fail()

    def remove(self, bucket: str, paths: list[str]) -> None:
        raise self._fail()

    def upload(self, bucket: str, path: str, data: bytes, content_type: str) -> None:
        raise self._fail()

    def download(self, bucket: str, path: str) -> bytes:
        raise self._fail()


class SupabaseStorageClient:
    def __init__(self, base_url: str, service_key: str, timeout: float = 10.0) -> None:
        self._origin = base_url.rstrip("/")
        self._api = f"{self._origin}/storage/v1"
        self._http = httpx.Client(
            timeout=timeout,
            headers={"apikey": service_key, "Authorization": f"Bearer {service_key}"},
        )

    def close(self) -> None:
        self._http.close()

    # -- helpers ------------------------------------------------------------
    def _absolute(self, relative: str) -> str:
        if relative.startswith("http"):
            return relative
        if relative.startswith("/storage/v1"):
            return f"{self._origin}{relative}"
        return f"{self._api}{relative}"

    def _post(self, url: str, json: dict) -> httpx.Response:
        try:
            response = self._http.post(url, json=json)
        except httpx.HTTPError as exc:
            logger.error("Storage request failed: %s", exc)
            raise BadGatewayError("File storage is unavailable.", code="storage_error") from None
        if response.status_code >= 400:
            logger.error("Storage returned %s: %s", response.status_code, response.text[:200])
            raise BadGatewayError("File storage request failed.", code="storage_error")
        return response

    # -- API ----------------------------------------------------------------
    def sign_download(self, bucket: str, path: str, expires_in: int) -> str:
        response = self._post(
            f"{self._api}/object/sign/{bucket}/{quote(path, safe='/')}", {"expiresIn": expires_in}
        )
        return self._absolute(response.json()["signedURL"])

    def sign_downloads(self, bucket: str, paths: list[str], expires_in: int) -> dict[str, str | None]:
        if not paths:
            return {}
        response = self._post(
            f"{self._api}/object/sign/{bucket}", {"expiresIn": expires_in, "paths": paths}
        )
        result: dict[str, str | None] = {p: None for p in paths}
        for item in response.json():
            if item.get("signedURL") and not item.get("error"):
                result[item["path"]] = self._absolute(item["signedURL"])
        return result

    def create_upload_url(self, bucket: str, path: str) -> SignedUpload:
        response = self._post(
            f"{self._api}/object/upload/sign/{bucket}/{quote(path, safe='/')}", {}
        )
        url = self._absolute(response.json()["url"])
        token = (parse_qs(urlparse(url).query).get("token") or [""])[0]
        return SignedUpload(path=path, upload_url=url, token=token)

    def exists(self, bucket: str, path: str) -> bool:
        folder, _, name = path.rpartition("/")
        response = self._post(
            f"{self._api}/object/list/{bucket}",
            {"prefix": folder, "search": name, "limit": 100},
        )
        return any(item.get("name") == name for item in response.json())

    def upload(self, bucket: str, path: str, data: bytes, content_type: str) -> None:
        """Server-side upload (used for files the backend generated itself, e.g. processed filter pictures)."""
        try:
            response = self._http.post(
                f"{self._api}/object/{bucket}/{quote(path, safe='/')}",
                content=data,
                headers={"Content-Type": content_type, "x-upsert": "false"},
                timeout=30.0,
            )
        except httpx.HTTPError as exc:
            logger.error("Storage upload failed: %s", exc)
            raise BadGatewayError("File storage is unavailable.", code="storage_error") from None
        if response.status_code >= 400:
            logger.error("Storage upload returned %s: %s", response.status_code, response.text[:200])
            raise BadGatewayError("File storage request failed.", code="storage_error")

    def download(self, bucket: str, path: str) -> bytes:
        """Server-side read of a stored object (never exposed to clients)."""
        try:
            response = self._http.get(f"{self._api}/object/{bucket}/{quote(path, safe='/')}", timeout=30.0)
        except httpx.HTTPError as exc:
            logger.error("Storage download failed: %s", exc)
            raise BadGatewayError("File storage is unavailable.", code="storage_error") from None
        if response.status_code >= 400:
            logger.error("Storage download returned %s", response.status_code)
            raise BadGatewayError("File storage request failed.", code="storage_error")
        return response.content

    def remove(self, bucket: str, paths: list[str]) -> None:
        if not paths:
            return
        try:
            response = self._http.request("DELETE", f"{self._api}/object/{bucket}", json={"prefixes": paths})
        except httpx.HTTPError as exc:
            logger.error("Storage delete failed: %s", exc)
            raise BadGatewayError("File storage is unavailable.", code="storage_error") from None
        if response.status_code >= 400:
            logger.error("Storage delete returned %s", response.status_code)
            raise BadGatewayError("File storage request failed.", code="storage_error")


def create_storage_client(settings: Settings) -> StorageClient:
    key = settings.supabase_service_role_key.get_secret_value()
    if not settings.supabase_url or not key:
        logger.warning("Supabase Storage is not configured (SUPABASE_URL / service-role key missing).")
        return UnconfiguredStorage()
    return SupabaseStorageClient(settings.supabase_url, key)
