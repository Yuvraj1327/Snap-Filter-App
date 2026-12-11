from typing import Annotated
from uuid import UUID

from fastapi import APIRouter, Query, Response

from app.api.deps import FeedbackServiceDep
from app.schemas.common import Page
from app.schemas.feedback import (
    AdminFeedbackOut,
    AdminFeedbackUpdate,
    FeedbackStatus,
    FeedbackSummary,
    FeedbackType,
)
from app.utils.pagination import PageDep

router = APIRouter(prefix="/feedback", tags=["admin: feedback & support"])


@router.get("/summary", response_model=FeedbackSummary, summary="Counts per status")
def summary(service: FeedbackServiceDep):
    return service.summary()


@router.get("", response_model=Page[AdminFeedbackOut], summary="List feedback and support requests")
def list_feedback(
    service: FeedbackServiceDep,
    page: PageDep,
    status: FeedbackStatus | None = None,
    type: FeedbackType | None = None,  # noqa: A002 - public query parameter name
    q: Annotated[str | None, Query(min_length=1, max_length=100)] = None,
):
    return service.list(page, status=status, type_=type, q=q)


@router.get("/{feedback_id}", response_model=AdminFeedbackOut, summary="Feedback details")
def get_feedback(feedback_id: UUID, service: FeedbackServiceDep):
    return service.get(feedback_id)


@router.patch("/{feedback_id}", response_model=AdminFeedbackOut, summary="Set status / internal note")
def update_feedback(feedback_id: UUID, body: AdminFeedbackUpdate, service: FeedbackServiceDep):
    return service.update(feedback_id, body)


@router.delete("/{feedback_id}", status_code=204, summary="Delete a feedback entry")
def delete_feedback(feedback_id: UUID, service: FeedbackServiceDep) -> Response:
    service.delete(feedback_id)
    return Response(status_code=204)
