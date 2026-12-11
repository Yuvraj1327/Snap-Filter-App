"""Admin account, preferences, featured filters, referrals and analytics schemas."""

from datetime import date, datetime
from typing import Annotated, Literal
from uuid import UUID

from pydantic import BaseModel, ConfigDict, Field, StringConstraints

from app.schemas.admin import DailyCount, FilterUsageRow
from app.schemas.common import ShortName

# ---- admin's own profile and preferences ------------------------------------


class AdminProfileOut(BaseModel):
    id: UUID
    email: str | None
    full_name: str | None
    role: str
    avatar_path: str | None
    avatar_url: str | None = Field(None, description="Short-lived signed URL")
    created_at: datetime


class AdminProfileUpdate(BaseModel):
    """Email and password are changed through Supabase Auth, never here."""

    model_config = ConfigDict(extra="forbid")

    full_name: ShortName | None = None
    avatar_path: Annotated[str | None, StringConstraints(max_length=300)] = None


class AvatarUploadRequest(BaseModel):
    model_config = ConfigDict(extra="forbid")

    filename: str = Field(min_length=1, max_length=120)


Theme = Literal["light", "dark", "system"]


class AdminPreferences(BaseModel):
    theme: Theme
    in_app_new_users: bool
    in_app_feedback: bool
    in_app_subscriptions: bool
    in_app_referrals: bool
    in_app_important_alerts: bool
    email_enabled: bool
    email_new_users: bool
    email_feedback: bool
    email_subscriptions: bool
    email_important_alerts: bool
    email_delivery_configured: bool = Field(
        False, description="False until the backend has an email provider; saved choices then have no effect yet"
    )


class AdminPreferencesUpdate(BaseModel):
    model_config = ConfigDict(extra="forbid")

    theme: Theme | None = None
    in_app_new_users: bool | None = None
    in_app_feedback: bool | None = None
    in_app_subscriptions: bool | None = None
    in_app_referrals: bool | None = None
    in_app_important_alerts: bool | None = None
    email_enabled: bool | None = None
    email_new_users: bool | None = None
    email_feedback: bool | None = None
    email_subscriptions: bool | None = None
    email_important_alerts: bool | None = None


# ---- featured filters -------------------------------------------------------


class FeaturedFilterOut(BaseModel):
    id: UUID
    name: str
    category_name: str
    thumbnail_url: str | None
    is_active: bool = Field(description="Inactive filters are featured but hidden from customers")
    featured_order: int
    featured_at: datetime


class FeaturedUpdate(BaseModel):
    model_config = ConfigDict(extra="forbid")

    featured_order: int = Field(0, ge=0, le=100000)


# ---- referrals --------------------------------------------------------------


class AdminReferralOut(BaseModel):
    id: UUID
    referrer_id: UUID
    referrer_email: str | None
    referrer_name: str | None
    referred_id: UUID
    referred_email: str | None
    referred_name: str | None
    referral_code_used: str
    created_at: datetime


class TopReferrer(BaseModel):
    user_id: UUID
    email: str | None
    full_name: str | None
    referrals: int


class ReferralSummary(BaseModel):
    total: int
    last_7_days: int
    last_30_days: int
    unique_referrers: int
    referred_share_of_users: float | None = Field(
        description="Referred users / all registered users, or null when there are no users"
    )
    top_referrers: list[TopReferrer]
    series: list[DailyCount] = Field(description="Referrals per day over the last 30 days (UTC)")


# ---- analytics --------------------------------------------------------------


class FilterAnalyticsRow(BaseModel):
    filter_id: UUID
    filter_name: str
    category_name: str
    is_active: bool
    views: int
    applied: int
    captured: int
    unique_users: int
    apply_rate: float | None = Field(description="applied / views, or null when the filter has no views")


class FilterAnalyticsReport(BaseModel):
    date_from: date
    date_to: date
    totals: dict[str, int]
    rows: list[FilterAnalyticsRow]


class TrendingFilter(BaseModel):
    filter_id: UUID
    filter_name: str
    category_name: str
    thumbnail_url: str | None
    is_active: bool
    is_featured: bool
    events: int = Field(description="`filter_applied` events inside the window")
    previous_events: int = Field(description="The same count in the window immediately before it")
    unique_users: int


class TrendingReport(BaseModel):
    window_days: int
    event_type: str
    rows: list[TrendingFilter]


# ---- dashboard insights ------------------------------------------------------


class RecentFilter(BaseModel):
    id: UUID
    name: str
    category_name: str
    is_active: bool
    created_at: datetime


class DailySubscriptions(BaseModel):
    day: date
    new_subscriptions: int


class DailyActivity(BaseModel):
    day: date
    events: int
    active_users: int


class ReferralActivity(BaseModel):
    total: int
    last_7_days: int
    last_30_days: int
    series: list[DailyCount]


class FilterUsageStats(BaseModel):
    views_last_7_days: int
    applied_last_7_days: int
    captured_last_7_days: int
    views_last_30_days: int
    applied_last_30_days: int
    captured_last_30_days: int


class DashboardAlert(BaseModel):
    kind: Literal["maintenance", "force_update", "feedback", "filters_incomplete", "subscriptions_expiring"]
    severity: Literal["info", "warning"]
    message: str
    count: int | None = None


class DashboardInsights(BaseModel):
    generated_at: datetime
    days: int
    popular_filters: list[FilterUsageRow]
    recent_filters: list[RecentFilter]
    filter_usage: FilterUsageStats
    registrations: list[DailyCount]
    activity: list[DailyActivity]
    subscriptions: list[DailySubscriptions]
    referrals: ReferralActivity
    alerts: list[DashboardAlert]
