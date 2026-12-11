from fastapi import APIRouter

from app.api.deps import CurrentUserDep, FeedbackServiceDep
from app.schemas.feedback import FeedbackCreate, FeedbackReceived

router = APIRouter(prefix="/feedback", tags=["feedback"])


@router.post("", response_model=FeedbackReceived, status_code=201, summary="Send feedback or a support request")
def submit_feedback(body: FeedbackCreate, user: CurrentUserDep, service: FeedbackServiceDep) -> FeedbackReceived:
    return service.submit(user, body)
