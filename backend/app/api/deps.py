"""Shared FastAPI dependencies: settings, database, authentication, authorization
and service factories.

Authentication  = Supabase token verification (app/core/security.py)
Authorization   = role/status read from `profiles` on EVERY request
"""

from collections.abc import Iterator
from typing import Annotated

from fastapi import Depends, Request
from fastapi.security import HTTPAuthorizationCredentials, HTTPBearer
from psycopg import Connection
from psycopg_pool import ConnectionPool

from app.config import Settings, get_settings
from app.core.exceptions import ForbiddenError, ServiceUnavailableError, UnauthorizedError
from app.core.security import TokenClaims, TokenVerifier
from app.integrations.auth_admin import AuthAdminClient
from app.integrations.purchases import PurchaseVerifier
from app.integrations.push import PushProvider
from app.integrations.storage import StorageClient
from app.models.user import CurrentUser
from app.repositories.base import Row
from app.repositories.profiles import ProfileRepository
from app.services.admin_account import AdminAccountService
from app.services.admin_catalog import AdminCatalogService
from app.services.admin_referrals import AdminReferralService
from app.services.admin_revenue import AdminRevenueService
from app.services.admin_styles import AdminStyleService
from app.services.admin_users import AdminUserService
from app.services.app_config import AppConfigService
from app.services.catalog import CatalogService
from app.services.feedback import FeedbackService
from app.services.notifications import NotificationService
from app.services.referrals import ReferralService
from app.services.reports import ReportService
from app.services.subscriptions import SubscriptionService
from app.services.usage import UsageService
from app.services.users import UserService

SettingsDep = Annotated[Settings, Depends(get_settings)]


def get_app_settings(request: Request) -> Settings:
    return request.app.state.settings


AppSettingsDep = Annotated[Settings, Depends(get_app_settings)]

bearer_scheme = HTTPBearer(
    auto_error=False,
    description="Supabase access token (JWT) obtained from Supabase Auth sign-in.",
)


# ---------------------------------------------------------------- database
def get_pool(request: Request) -> ConnectionPool:
    pool = getattr(request.app.state, "pool", None)
    if pool is None:
        raise ServiceUnavailableError("The database is not configured.", code="database_not_configured")
    return pool


def get_conn(pool: Annotated[ConnectionPool, Depends(get_pool)]) -> Iterator[Connection[Row]]:
    with pool.connection() as conn:
        yield conn


ConnDep = Annotated[Connection[Row], Depends(get_conn)]


# ---------------------------------------------------------------- integrations
def get_storage(request: Request) -> StorageClient:
    return request.app.state.storage


def get_push_provider(request: Request) -> PushProvider | None:
    return request.app.state.push_provider


def get_purchase_verifier(request: Request) -> PurchaseVerifier:
    return request.app.state.purchase_verifier


def get_auth_admin(request: Request) -> AuthAdminClient:
    return request.app.state.auth_admin


def get_token_verifier(request: Request) -> TokenVerifier:
    return request.app.state.token_verifier


StorageDep = Annotated[StorageClient, Depends(get_storage)]


# ---------------------------------------------------------------- authentication / authorization
def get_claims(
    credentials: Annotated[HTTPAuthorizationCredentials | None, Depends(bearer_scheme)],
    verifier: Annotated[TokenVerifier, Depends(get_token_verifier)],
) -> TokenClaims:
    """Step 1: verify the Supabase token. Runs before any database connection is taken."""
    if credentials is None:
        raise UnauthorizedError("Missing bearer token.", code="missing_token")
    return verifier.verify(credentials.credentials)


def get_current_user(claims: Annotated[TokenClaims, Depends(get_claims)], conn: ConnDep) -> CurrentUser:
    """Step 2: load the account. Role and status come from the database, not the token."""
    profile = ProfileRepository(conn).get(claims.user_id)
    if profile is None:
        # A valid Supabase user without a profile row should be impossible (signup trigger).
        raise ForbiddenError("No profile exists for this account.", code="profile_not_found")
    if not profile["is_active"]:
        raise ForbiddenError("This account has been disabled.", code="account_disabled")

    return CurrentUser(
        id=profile["id"],
        email=profile["email"],
        full_name=profile["full_name"],
        language_code=profile["language_code"],
        role=profile["role"],
        is_active=profile["is_active"],
        referral_code=profile["referral_code"],
        created_at=profile["created_at"],
        token_expires_at=claims.expires_at,
    )


CurrentUserDep = Annotated[CurrentUser, Depends(get_current_user)]


def require_admin(user: CurrentUserDep) -> CurrentUser:
    if not user.is_admin:
        raise ForbiddenError("Administrator access is required.", code="admin_required")
    return user


AdminDep = Annotated[CurrentUser, Depends(require_admin)]


# ---------------------------------------------------------------- service factories
def get_user_service(
    conn: ConnDep,
    storage: StorageDep,
    settings: AppSettingsDep,
    auth_admin: Annotated[AuthAdminClient, Depends(get_auth_admin)],
) -> UserService:
    return UserService(conn, storage, settings, auth_admin)


def get_catalog_service(conn: ConnDep, storage: StorageDep, settings: AppSettingsDep) -> CatalogService:
    return CatalogService(conn, storage, settings)


def get_admin_catalog_service(conn: ConnDep, storage: StorageDep, settings: AppSettingsDep) -> AdminCatalogService:
    return AdminCatalogService(conn, storage, settings)


def get_admin_style_service(conn: ConnDep, storage: StorageDep, settings: AppSettingsDep) -> AdminStyleService:
    return AdminStyleService(conn, storage, settings)


def get_admin_revenue_service(
    conn: ConnDep, verifier: Annotated[PurchaseVerifier, Depends(get_purchase_verifier)]
) -> AdminRevenueService:
    return AdminRevenueService(conn, verifier)


def get_subscription_service(
    conn: ConnDep, verifier: Annotated[PurchaseVerifier, Depends(get_purchase_verifier)]
) -> SubscriptionService:
    return SubscriptionService(conn, verifier)


def get_referral_service(conn: ConnDep) -> ReferralService:
    return ReferralService(conn)


def get_notification_service(
    conn: ConnDep, push: Annotated[PushProvider | None, Depends(get_push_provider)]
) -> NotificationService:
    return NotificationService(conn, push)


def get_usage_service(conn: ConnDep) -> UsageService:
    return UsageService(conn)


def get_admin_user_service(conn: ConnDep) -> AdminUserService:
    return AdminUserService(conn)


def get_report_service(conn: ConnDep, storage: StorageDep, settings: AppSettingsDep) -> ReportService:
    return ReportService(conn, storage, settings)


def get_app_config_service(conn: ConnDep, storage: StorageDep, settings: AppSettingsDep) -> AppConfigService:
    return AppConfigService(conn, storage, settings)


def get_feedback_service(conn: ConnDep) -> FeedbackService:
    return FeedbackService(conn)


def get_admin_referral_service(conn: ConnDep) -> AdminReferralService:
    return AdminReferralService(conn)


def get_admin_account_service(conn: ConnDep, storage: StorageDep, settings: AppSettingsDep) -> AdminAccountService:
    # No email provider exists yet, so saved email preferences cannot be acted on.
    return AdminAccountService(conn, storage, settings, email_configured=False)


UserServiceDep = Annotated[UserService, Depends(get_user_service)]
CatalogServiceDep = Annotated[CatalogService, Depends(get_catalog_service)]
AdminCatalogServiceDep = Annotated[AdminCatalogService, Depends(get_admin_catalog_service)]
AdminStyleServiceDep = Annotated[AdminStyleService, Depends(get_admin_style_service)]
AdminRevenueServiceDep = Annotated[AdminRevenueService, Depends(get_admin_revenue_service)]
SubscriptionServiceDep = Annotated[SubscriptionService, Depends(get_subscription_service)]
ReferralServiceDep = Annotated[ReferralService, Depends(get_referral_service)]
NotificationServiceDep = Annotated[NotificationService, Depends(get_notification_service)]
UsageServiceDep = Annotated[UsageService, Depends(get_usage_service)]
AdminUserServiceDep = Annotated[AdminUserService, Depends(get_admin_user_service)]
ReportServiceDep = Annotated[ReportService, Depends(get_report_service)]
AppConfigServiceDep = Annotated[AppConfigService, Depends(get_app_config_service)]
FeedbackServiceDep = Annotated[FeedbackService, Depends(get_feedback_service)]
AdminReferralServiceDep = Annotated[AdminReferralService, Depends(get_admin_referral_service)]
AdminAccountServiceDep = Annotated[AdminAccountService, Depends(get_admin_account_service)]
