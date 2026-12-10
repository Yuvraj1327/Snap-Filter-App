from uuid import UUID

from fastapi import APIRouter

from app.api.deps import AdminDep, NotificationServiceDep
from app.schemas.common import Page
from app.schemas.notifications import AdminNotificationOut, NotificationCreate, SendRequest, SendResult
from app.utils.pagination import PageDep

router = APIRouter(prefix="/notifications", tags=["admin: notifications"])


@router.post("", response_model=AdminNotificationOut, status_code=201, summary="Create a notification (not sent yet)")
def create_notification(body: NotificationCreate, admin: AdminDep, service: NotificationServiceDep):
    return service.admin_create(admin, body)


@router.get("", response_model=Page[AdminNotificationOut], summary="List notifications with delivery counts")
def list_notifications(service: NotificationServiceDep, page: PageDep):
    return service.admin_list(page)


@router.get("/{notification_id}", response_model=AdminNotificationOut, summary="Notification details")
def get_notification(notification_id: UUID, service: NotificationServiceDep):
    return service.admin_get(notification_id)


@router.post(
    "/{notification_id}/send",
    response_model=SendResult,
    summary="Send a notification to all users or a list of users",
    description="Creates the in-app inbox entries and pushes to registered devices through the configured "
    "provider. Returns 503 `push_provider_not_configured` (and changes nothing) while no provider exists.",
    responses={503: {"description": "No push provider is configured"}},
)
def send_notification(notification_id: UUID, service: NotificationServiceDep, body: SendRequest | None = None):
    return service.admin_send(notification_id, body or SendRequest())
