"""Helpers for turning stored file paths into short-lived signed URLs."""

import logging
from collections.abc import Iterable

from app.core.exceptions import AppError
from app.integrations.storage import StorageClient

logger = logging.getLogger(__name__)


def sign_many(storage: StorageClient, bucket: str, paths: Iterable[str | None], ttl: int) -> dict[str, str | None]:
    """Batch-sign paths for list views. If storage is down or unconfigured the
    lists still load, with `None` URLs (logged); single-item endpoints do NOT
    degrade and raise instead."""
    unique = sorted({p for p in paths if p})
    if not unique:
        return {}
    try:
        return storage.sign_downloads(bucket, unique, ttl)
    except AppError as exc:
        logger.warning("Could not sign %d file URLs: %s", len(unique), exc.code)
        return {p: None for p in unique}
