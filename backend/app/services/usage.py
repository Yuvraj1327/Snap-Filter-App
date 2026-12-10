from psycopg import Connection

from app.core.exceptions import UnprocessableError
from app.models.user import CurrentUser
from app.repositories.base import Row
from app.repositories.usage import UsageRepository
from app.schemas.usage import UsageEventCreate, UsageEventOut


class UsageService:
    def __init__(self, conn: Connection[Row]) -> None:
        self.usage = UsageRepository(conn)

    def record(self, user: CurrentUser, body: UsageEventCreate) -> UsageEventOut:
        # The user id always comes from the verified token, never from the request.
        if body.filter_id is not None and not self.usage.filter_exists(body.filter_id):
            raise UnprocessableError("The filter does not exist.", code="filter_not_found")
        row = self.usage.insert_event(user.id, body.event_type, body.filter_id, body.platform, body.metadata)
        return UsageEventOut(**row)
