from uuid import UUID

from psycopg import Connection

from app.core.exceptions import NotFoundError, TooManyRequestsError
from app.models.user import CurrentUser
from app.repositories.base import Row
from app.repositories.feedback import FeedbackRepository
from app.schemas.common import Page
from app.schemas.feedback import (
    AdminFeedbackOut,
    AdminFeedbackUpdate,
    FeedbackCreate,
    FeedbackReceived,
    FeedbackSummary,
)
from app.utils.pagination import PageParams

# Keeps a buggy or abusive client from flooding the admin inbox.
MAX_FEEDBACK_PER_HOUR = 10


class FeedbackService:
    def __init__(self, conn: Connection[Row]) -> None:
        self.feedback = FeedbackRepository(conn)

    # customer
    def submit(self, user: CurrentUser, body: FeedbackCreate) -> FeedbackReceived:
        if self.feedback.count_recent(user.id) >= MAX_FEEDBACK_PER_HOUR:
            raise TooManyRequestsError(
                "You have sent a lot of feedback recently. Please try again later.", code="feedback_rate_limited"
            )
        row = self.feedback.create(user.id, user.email, body.model_dump())
        return FeedbackReceived(**row)

    # admin
    def list(self, page: PageParams, *, status: str | None, type_: str | None, q: str | None) -> Page[AdminFeedbackOut]:
        rows, total = self.feedback.list(status=status, type_=type_, q=q, limit=page.page_size, offset=page.offset)
        return Page(items=[AdminFeedbackOut(**r) for r in rows], total=total, page=page.page, page_size=page.page_size)

    def get(self, feedback_id: UUID) -> AdminFeedbackOut:
        row = self.feedback.get(feedback_id)
        if row is None:
            raise NotFoundError("Feedback not found.", code="feedback_not_found")
        return AdminFeedbackOut(**row)

    def update(self, feedback_id: UUID, body: AdminFeedbackUpdate) -> AdminFeedbackOut:
        self.get(feedback_id)
        values = body.model_dump(exclude_unset=True)
        if values.get("status") is None:
            values.pop("status", None)
        if "admin_note" in values:
            values["admin_note"] = (values["admin_note"] or "").strip() or None
        self.feedback.update(feedback_id, values)
        return self.get(feedback_id)

    def delete(self, feedback_id: UUID) -> None:
        self.get(feedback_id)
        self.feedback.delete(feedback_id)

    def summary(self) -> FeedbackSummary:
        return FeedbackSummary(**self.feedback.summary())
