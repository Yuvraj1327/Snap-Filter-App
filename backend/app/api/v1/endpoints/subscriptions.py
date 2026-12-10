from uuid import UUID

from fastapi import APIRouter

from app.api.deps import CurrentUserDep, SubscriptionServiceDep
from app.schemas.common import Page
from app.schemas.subscriptions import (
    PlanOut,
    SubscriptionOut,
    SubscriptionStatusOut,
    VerifyPurchaseRequest,
)
from app.utils.pagination import PageDep

router = APIRouter(tags=["subscriptions"])


@router.get("/subscription-plans", response_model=Page[PlanOut], summary="Available subscription plans")
def list_plans(_: CurrentUserDep, service: SubscriptionServiceDep, page: PageDep) -> Page[PlanOut]:
    return service.list_plans(page)


@router.get(
    "/subscriptions/me/status",
    response_model=SubscriptionStatusOut,
    summary="My current subscription status",
)
def my_status(user: CurrentUserDep, service: SubscriptionServiceDep) -> SubscriptionStatusOut:
    return service.my_status(user)


@router.get("/subscriptions/me", response_model=Page[SubscriptionOut], summary="My subscription history")
def my_history(user: CurrentUserDep, service: SubscriptionServiceDep, page: PageDep) -> Page[SubscriptionOut]:
    return service.my_history(user, page)


@router.get("/subscriptions/me/{subscription_id}", response_model=SubscriptionOut, summary="One of my subscriptions")
def my_subscription(subscription_id: UUID, user: CurrentUserDep, service: SubscriptionServiceDep) -> SubscriptionOut:
    return service.my_subscription(user, subscription_id)


@router.post(
    "/subscriptions/verify-purchase",
    response_model=SubscriptionOut,
    summary="Verify an Android/iOS purchase with the store",
    description="Checks the purchase with Google Play / the App Store and, only if the store confirms it, "
    "records the subscription for the caller. Until credentials for that store are configured this "
    "returns 501 `purchase_verification_not_configured` and never creates a subscription.",
    responses={501: {"description": "Purchase verification is not configured for this store"}},
)
def verify_purchase(
    body: VerifyPurchaseRequest, user: CurrentUserDep, service: SubscriptionServiceDep
) -> SubscriptionOut:
    return service.verify_purchase(user, body)
