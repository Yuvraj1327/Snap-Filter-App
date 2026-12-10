from fastapi import APIRouter

from app.api.deps import CurrentUserDep, ReferralServiceDep
from app.schemas.common import Page
from app.schemas.referrals import (
    ReferralApplied,
    ReferralCodeRequest,
    ReferralInfo,
    ReferralOut,
    ReferralValidation,
)
from app.utils.pagination import PageDep

router = APIRouter(prefix="/referrals", tags=["referrals"])


@router.get(
    "/me",
    response_model=ReferralInfo,
    summary="My referral code and totals",
    description="Every account receives its code automatically at sign-up; this returns it.",
)
def my_referral_info(user: CurrentUserDep, service: ReferralServiceDep) -> ReferralInfo:
    return service.info(user)


@router.get("/me/history", response_model=Page[ReferralOut], summary="People I have referred")
def my_referral_history(user: CurrentUserDep, service: ReferralServiceDep, page: PageDep) -> Page[ReferralOut]:
    return service.history(user, page)


@router.post("/validate", response_model=ReferralValidation, summary="Check whether a referral code is valid")
def validate_code(body: ReferralCodeRequest, _: CurrentUserDep, service: ReferralServiceDep) -> ReferralValidation:
    return service.validate(body.code)


@router.post(
    "/apply",
    response_model=ReferralApplied,
    status_code=201,
    summary="Apply someone's referral code to my account (once)",
)
def apply_code(body: ReferralCodeRequest, user: CurrentUserDep, service: ReferralServiceDep) -> ReferralApplied:
    return service.apply(user, body.code)
