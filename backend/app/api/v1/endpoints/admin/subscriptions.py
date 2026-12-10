from uuid import UUID

from fastapi import APIRouter

from app.api.deps import SubscriptionServiceDep
from app.schemas.common import Page, SubscriptionStatus
from app.schemas.subscriptions import (
    AdminPlanOut,
    AdminSubscriptionOut,
    PlanCreate,
    PlanUpdate,
    SubscriptionAdminUpdate,
    SubscriptionGrant,
)
from app.utils.pagination import PageDep

router = APIRouter(tags=["admin: subscriptions"])

# ----------------------------------------------------------------- plans


@router.get("/subscription-plans", response_model=Page[AdminPlanOut], summary="List all plans")
def list_plans(service: SubscriptionServiceDep, page: PageDep, is_active: bool | None = None):
    return service.admin_list_plans(page, is_active)


@router.post("/subscription-plans", response_model=AdminPlanOut, status_code=201, summary="Create a plan")
def create_plan(body: PlanCreate, service: SubscriptionServiceDep):
    return service.admin_create_plan(body)


@router.get("/subscription-plans/{plan_id}", response_model=AdminPlanOut, summary="Plan details")
def get_plan(plan_id: UUID, service: SubscriptionServiceDep):
    return service.admin_get_plan(plan_id)


@router.patch("/subscription-plans/{plan_id}", response_model=AdminPlanOut, summary="Edit a plan")
def update_plan(plan_id: UUID, body: PlanUpdate, service: SubscriptionServiceDep):
    return service.admin_update_plan(plan_id, body)


@router.post("/subscription-plans/{plan_id}/enable", response_model=AdminPlanOut, summary="Enable a plan")
def enable_plan(plan_id: UUID, service: SubscriptionServiceDep):
    return service.admin_set_plan_active(plan_id, True)


@router.post("/subscription-plans/{plan_id}/disable", response_model=AdminPlanOut, summary="Disable a plan")
def disable_plan(plan_id: UUID, service: SubscriptionServiceDep):
    return service.admin_set_plan_active(plan_id, False)


# ----------------------------------------------------------------- subscriptions / subscribers


@router.get(
    "/subscriptions",
    response_model=Page[AdminSubscriptionOut],
    summary="List subscriptions / subscribers",
)
def list_subscriptions(
    service: SubscriptionServiceDep,
    page: PageDep,
    status: SubscriptionStatus | None = None,
    plan_id: UUID | None = None,
    user_id: UUID | None = None,
    only_valid: bool = False,
):
    return service.admin_list_subscriptions(
        page, status=status, plan_id=plan_id, user_id=user_id, only_valid=only_valid
    )


@router.post(
    "/subscriptions",
    response_model=AdminSubscriptionOut,
    status_code=201,
    summary="Grant a manual subscription",
    description="Creates a record with source='manual' and no store reference. Store purchases are never "
    "created here; they require verified purchase information.",
)
def grant_subscription(body: SubscriptionGrant, service: SubscriptionServiceDep):
    return service.admin_grant(body)


@router.get("/subscriptions/{subscription_id}", response_model=AdminSubscriptionOut, summary="Subscription details")
def get_subscription(subscription_id: UUID, service: SubscriptionServiceDep):
    return service.admin_get_subscription(subscription_id)


@router.patch(
    "/subscriptions/{subscription_id}",
    response_model=AdminSubscriptionOut,
    summary="Update subscription status or expiry",
)
def update_subscription(subscription_id: UUID, body: SubscriptionAdminUpdate, service: SubscriptionServiceDep):
    return service.admin_update_subscription(subscription_id, body)
