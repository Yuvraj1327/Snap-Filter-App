"""Admin user-management, dashboard and report schemas."""

from datetime import date, datetime
from uuid import UUID

from pydantic import BaseModel, ConfigDict, Field

from app.schemas.common import LanguageCode, ShortName, UserRole
from app.schemas.subscriptions import SubscriptionOut


class AdminUserOut(BaseModel):
    id: UUID
    email: str | None
    full_name: str | None
    language_code: str
    role: UserRole
    is_active: bool
    referral_code: str
    created_at: datetime
    updated_at: datetime


class AdminUserDetail(AdminUserOut):
    current_subscription: SubscriptionOut | None
    referrals_made: int
    was_referred: bool
    registered_devices: int


class AdminUserUpdate(BaseModel):
    """Role and account status can only be changed here (never by the user), and
    never for your own account."""

    model_config = ConfigDict(extra="forbid")

    role: UserRole | None = None
    is_active: bool | None = None
    full_name: ShortName | None = None
    language_code: LanguageCode | None = None


# ---- dashboard -------------------------------------------------------------


class UserStats(BaseModel):
    total: int
    active: int
    admins: int
    new_last_7_days: int
    new_last_30_days: int


class PlanSubscriberCount(BaseModel):
    plan_id: UUID
    plan_name: str
    active_subscribers: int


class SubscriptionStats(BaseModel):
    total_records: int
    active_now: int
    expiring_in_7_days: int
    by_plan: list[PlanSubscriberCount]


class CatalogStats(BaseModel):
    categories_total: int
    categories_active: int
    filters_total: int
    filters_active: int


class EventTypeCount(BaseModel):
    event_type: str
    events: int


class UsageOverview(BaseModel):
    events_last_7_days: int
    events_last_30_days: int
    active_users_last_7_days: int
    active_users_last_30_days: int
    top_event_types_last_30_days: list[EventTypeCount]


class DownloadsAvailability(BaseModel):
    available: bool
    note: str


class DashboardOut(BaseModel):
    generated_at: datetime
    users: UserStats
    subscriptions: SubscriptionStats
    catalog: CatalogStats
    usage: UsageOverview
    downloads: DownloadsAvailability


# ---- reports ---------------------------------------------------------------


class DailyUsagePoint(BaseModel):
    day: date
    event_type: str
    events: int
    unique_users: int


class UsageReport(BaseModel):
    date_from: date
    date_to: date
    total_events: int
    unique_users: int
    series: list[DailyUsagePoint]


class FilterUsageRow(BaseModel):
    filter_id: UUID
    filter_name: str
    events: int
    unique_users: int


class FilterUsageReport(BaseModel):
    date_from: date
    date_to: date
    event_type: str
    rows: list[FilterUsageRow]


class DailyCount(BaseModel):
    day: date
    count: int


class UserGrowthReport(BaseModel):
    date_from: date
    date_to: date
    total_registered: int = Field(description="Registrations inside the range")
    series: list[DailyCount]


class DownloadPoint(BaseModel):
    day: date
    platform: str | None
    first_opens: int


class DownloadsReport(BaseModel):
    """Downloads are NOT measured by the backend. The only related signal is the
    optional `first_open` usage event; the store consoles remain the source of truth."""

    data_available: bool
    note: str
    date_from: date
    date_to: date
    total_first_opens: int
    series: list[DownloadPoint]
