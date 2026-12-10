from uuid import UUID

from fastapi import APIRouter, Response

from app.api.deps import CurrentUserDep, NotificationServiceDep
from app.schemas.notifications import DeviceOut, DeviceRegister, DeviceUpdate, InboxPage
from app.utils.pagination import PageDep

router = APIRouter(tags=["notifications"])


@router.post(
    "/devices",
    response_model=DeviceOut,
    status_code=201,
    summary="Register this device for push notifications",
    description="Idempotent per push token. A token previously registered to another account is re-assigned to the caller.",
)
def register_device(body: DeviceRegister, user: CurrentUserDep, service: NotificationServiceDep) -> DeviceOut:
    return service.register_device(user, body)


@router.put("/devices/{device_id}", response_model=DeviceOut, summary="Update a device's push token")
def update_device(
    device_id: UUID, body: DeviceUpdate, user: CurrentUserDep, service: NotificationServiceDep
) -> DeviceOut:
    return service.update_device(user, device_id, body)


@router.delete("/devices/{device_id}", status_code=204, summary="Unregister a device (e.g. on logout)")
def remove_device(device_id: UUID, user: CurrentUserDep, service: NotificationServiceDep) -> Response:
    service.remove_device(user, device_id)
    return Response(status_code=204)


@router.get("/notifications", response_model=InboxPage, summary="My notifications")
def my_notifications(
    user: CurrentUserDep, service: NotificationServiceDep, page: PageDep, unread_only: bool = False
) -> InboxPage:
    return service.inbox(user, page, unread_only)


@router.post("/notifications/{notification_id}/read", status_code=204, summary="Mark a notification as read")
def mark_read(notification_id: UUID, user: CurrentUserDep, service: NotificationServiceDep) -> Response:
    service.mark_read(user, notification_id)
    return Response(status_code=204)
