"""Connection pool for the Supabase PostgreSQL database.

The backend connects with the project's database credentials, which bypass Row
Level Security. Therefore EVERY query must scope data by the verified user id or
sit behind `require_admin`; RLS is a safety net for direct client access, not the
backend's access control.

Connections run in autocommit mode: each statement is its own transaction, and
multi-statement operations use an explicit `with conn.transaction():` block.
`prepare_threshold=None` keeps this compatible with Supabase's transaction pooler.
"""

import logging

from psycopg.rows import dict_row
from psycopg_pool import ConnectionPool

from app.config import Settings

logger = logging.getLogger(__name__)


def create_pool(settings: Settings) -> ConnectionPool | None:
    dsn = settings.supabase_db_url.get_secret_value()
    if not dsn:
        logger.warning("SUPABASE_DB_URL is not set: database endpoints will return 503.")
        return None
    pool = ConnectionPool(
        dsn,
        min_size=settings.db_pool_min_size,
        max_size=max(settings.db_pool_max_size, settings.db_pool_min_size),
        kwargs={"autocommit": True, "row_factory": dict_row, "prepare_threshold": None},
        timeout=settings.db_pool_timeout_seconds,
        open=False,
        name="supabase-db",
    )
    pool.open()  # does not block; connection problems surface per request as 503
    return pool
