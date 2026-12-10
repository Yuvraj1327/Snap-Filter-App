import json
from typing import Any
from uuid import UUID

from psycopg.types.json import Jsonb

from app.repositories.base import Repository, Row


class UsageRepository(Repository):
    def filter_exists(self, filter_id: UUID) -> bool:
        return bool(self.scalar("select exists (select 1 from public.filters where id = %s)", [filter_id]))

    def insert_event(
        self,
        user_id: UUID,
        event_type: str,
        filter_id: UUID | None,
        platform: str | None,
        metadata: dict[str, Any],
    ) -> Row:
        return self.one(
            """insert into public.usage_events (user_id, event_type, filter_id, platform, metadata)
               values (%s, %s, %s, %s, %s) returning id, event_type, created_at""",
            [user_id, event_type, filter_id, platform, Jsonb(json.loads(json.dumps(metadata, default=str)))],
        )
