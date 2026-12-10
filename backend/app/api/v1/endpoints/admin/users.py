from typing import Annotated
from uuid import UUID

from fastapi import APIRouter, Query

from app.api.deps import AdminDep, AdminUserServiceDep
from app.schemas.admin import AdminUserDetail, AdminUserOut, AdminUserUpdate
from app.schemas.common import Page, UserRole
from app.utils.pagination import PageDep

router = APIRouter(prefix="/users", tags=["admin: users"])


@router.get("", response_model=Page[AdminUserOut], summary="List registered users")
def list_users(
    service: AdminUserServiceDep,
    page: PageDep,
    q: Annotated[str | None, Query(min_length=1, max_length=100, description="Search email or name")] = None,
    role: UserRole | None = None,
    is_active: bool | None = None,
):
    return service.list(page, q=q, role=role, is_active=is_active)


@router.get("/{user_id}", response_model=AdminUserDetail, summary="User details")
def get_user(user_id: UUID, service: AdminUserServiceDep):
    return service.detail(user_id)


@router.patch(
    "/{user_id}",
    response_model=AdminUserDetail,
    summary="Update a user (role, enable/disable, profile fields)",
    description="Role and account status can only be changed here, and never on your own account.",
    responses={403: {"description": "Admin role required, or attempt to change your own role/status"}},
)
def update_user(user_id: UUID, body: AdminUserUpdate, admin: AdminDep, service: AdminUserServiceDep):
    return service.update(admin, user_id, body)
