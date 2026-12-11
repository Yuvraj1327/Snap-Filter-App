from typing import Annotated
from uuid import UUID

from fastapi import APIRouter, Query, Response

from app.api.deps import AdminReferralServiceDep
from app.schemas.admin_extra import AdminReferralOut, ReferralSummary
from app.schemas.common import Page
from app.utils.pagination import PageDep

router = APIRouter(prefix="/referrals", tags=["admin: referrals"])


@router.get("/summary", response_model=ReferralSummary, summary="Referral totals, top referrers and trend")
def summary(service: AdminReferralServiceDep):
    return service.summary()


@router.get("", response_model=Page[AdminReferralOut], summary="All referrals")
def list_referrals(
    service: AdminReferralServiceDep,
    page: PageDep,
    q: Annotated[str | None, Query(min_length=1, max_length=100, description="Email, name or code")] = None,
    referrer_id: UUID | None = None,
):
    return service.list(page, q=q, referrer_id=referrer_id)


@router.delete(
    "/{referral_id}",
    status_code=204,
    summary="Revoke a referral",
    description="Removes the link. The referred user may then apply a code again.",
)
def revoke_referral(referral_id: UUID, service: AdminReferralServiceDep) -> Response:
    service.revoke(referral_id)
    return Response(status_code=204)
