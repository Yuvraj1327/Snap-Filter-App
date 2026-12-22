from datetime import date
from typing import Annotated
from uuid import UUID

from fastapi import APIRouter, Query

from app.api.deps import AdminRevenueServiceDep
from app.schemas.admin_revenue import MonetizationStatus, RevenueOverview, RevenueTransaction
from app.schemas.common import Page, Platform
from app.utils.pagination import PageDep

router = APIRouter(prefix="/revenue", tags=["admin: revenue"])

DateFrom = Annotated[date | None, Query(description="Inclusive, UTC. Default: 29 days before date_to")]
DateTo = Annotated[date | None, Query(description="Inclusive, UTC. Default: today")]


@router.get(
    "/monetization",
    response_model=MonetizationStatus,
    summary="What the system can and cannot report as revenue, and the integrations still missing",
)
def monetization(service: AdminRevenueServiceDep):
    return service.monetization()


@router.get(
    "/overview",
    response_model=RevenueOverview,
    summary="Totals, monthly / yearly / daily series and breakdowns of store-verified purchases",
    description="Amounts are the plans' REFERENCE prices of subscriptions created from a store-verified purchase (`amount_basis`). "
    "Manual grants are excluded and currencies are never added together.",
)
def overview(service: AdminRevenueServiceDep, date_from: DateFrom = None, date_to: DateTo = None):
    return service.overview(date_from, date_to)


@router.get(
    "/transactions",
    response_model=Page[RevenueTransaction],
    summary="Store-verified purchases (newest first)",
)
def transactions(
    service: AdminRevenueServiceDep,
    page: PageDep,
    date_from: DateFrom = None,
    date_to: DateTo = None,
    platform: Platform | None = None,
    plan_id: UUID | None = None,
    q: Annotated[str | None, Query(min_length=1, max_length=100, description="User email or store transaction id")] = None,
):
    return service.transactions(page, date_from=date_from, date_to=date_to, platform=platform, plan_id=plan_id, q=q)
