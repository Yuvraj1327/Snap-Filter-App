"""Database connectivity (Supabase PostgreSQL)."""

from app.database.pool import create_pool

__all__ = ["create_pool"]
