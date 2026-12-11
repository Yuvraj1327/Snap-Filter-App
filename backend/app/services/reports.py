"""Admin dashboard and report assembly.

Reports reflect only what is stored. In particular, app downloads are not measured
by this system: see `downloads_report`.
"""

from datetime import date, datetime, time, timedelta, timezone

from psycopg import Connection

from app.config import Settings
from app.core.exceptions import UnprocessableError
from app.integrations.storage import StorageClient
from app.repositories.app_config import AppSettingsRepository
from app.repositories.base import Row
from app.repositories.reports import ReportRepository
from app.schemas.admin import (
    CatalogStats,
    DailyCount,
    DailyUsagePoint,
    DashboardOut,
    DownloadPoint,
    DownloadsAvailability,
    DownloadsReport,
    EventTypeCount,
    FilterUsageReport,
    FilterUsageRow,
    PlanSubscriberCount,
    SubscriptionStats,
    UsageOverview,
    UsageReport,
    UserGrowthReport,
    UserStats,
)
from app.schemas.admin_extra import (
    DailyActivity,
    DailySubscriptions,
    DashboardAlert,
    DashboardInsights,
    FilterAnalyticsReport,
    FilterAnalyticsRow,
    FilterUsageStats,
    RecentFilter,
    ReferralActivity,
    TrendingFilter,
    TrendingReport,
)
from app.services.media import sign_many

MAX_RANGE_DAYS = 366
DOWNLOADS_NOTE = (
    "The backend does not measure app downloads. Official download numbers come from Google Play "
    "Console and App Store Connect. The only related signal is the optional 'first_open' usage event "
    "reported by the app."
)


def resolve_range(date_from: date | None, date_to: date | None) -> tuple[date, date, datetime, datetime]:
    """Inclusive date range -> UTC [start, end) timestamps. Defaults to the last 30 days."""
    end_day = date_to or datetime.now(timezone.utc).date()
    start_day = date_from or end_day - timedelta(days=29)
    if start_day > end_day:
        raise UnprocessableError("date_from must not be after date_to.", code="invalid_date_range")
    if (end_day - start_day).days + 1 > MAX_RANGE_DAYS:
        raise UnprocessableError(f"The range may cover at most {MAX_RANGE_DAYS} days.", code="date_range_too_large")
    start = datetime.combine(start_day, time.min, tzinfo=timezone.utc)
    end = datetime.combine(end_day + timedelta(days=1), time.min, tzinfo=timezone.utc)
    return start_day, end_day, start, end


class ReportService:
    def __init__(
        self, conn: Connection[Row], storage: StorageClient | None = None, settings: Settings | None = None
    ) -> None:
        self.reports = ReportRepository(conn)
        self.app_settings = AppSettingsRepository(conn)
        self.storage = storage
        self.settings = settings

    def dashboard(self) -> DashboardOut:
        r = self.reports
        has_first_open = r.has_events("first_open")
        return DashboardOut(
            generated_at=datetime.now(timezone.utc),
            users=UserStats(**r.user_stats()),
            subscriptions=SubscriptionStats(
                **r.subscription_totals(), by_plan=[PlanSubscriberCount(**row) for row in r.subscribers_by_plan()]
            ),
            catalog=CatalogStats(**r.catalog_stats()),
            usage=UsageOverview(
                **r.usage_overview(),
                top_event_types_last_30_days=[EventTypeCount(**row) for row in r.top_event_types()],
            ),
            downloads=DownloadsAvailability(
                available=has_first_open,
                note=DOWNLOADS_NOTE
                if not has_first_open
                else "Partial: counts 'first_open' events only. " + DOWNLOADS_NOTE,
            ),
        )

    def usage(
        self, date_from: date | None, date_to: date | None, event_type: str | None, platform: str | None
    ) -> UsageReport:
        start_day, end_day, start, end = resolve_range(date_from, date_to)
        totals = self.reports.usage_totals(start, end, event_type, platform)
        series = self.reports.usage_series(start, end, event_type, platform)
        return UsageReport(
            date_from=start_day,
            date_to=end_day,
            total_events=totals["total_events"],
            unique_users=totals["unique_users"],
            series=[DailyUsagePoint(**row) for row in series],
        )

    def filter_usage(
        self, date_from: date | None, date_to: date | None, event_type: str, limit: int
    ) -> FilterUsageReport:
        start_day, end_day, start, end = resolve_range(date_from, date_to)
        rows = self.reports.filter_usage(start, end, event_type, limit)
        return FilterUsageReport(
            date_from=start_day, date_to=end_day, event_type=event_type, rows=[FilterUsageRow(**r) for r in rows]
        )

    def user_growth(self, date_from: date | None, date_to: date | None) -> UserGrowthReport:
        start_day, end_day, start, end = resolve_range(date_from, date_to)
        rows = self.reports.registrations_by_day(start, end)
        return UserGrowthReport(
            date_from=start_day,
            date_to=end_day,
            total_registered=sum(r["count"] for r in rows),
            series=[DailyCount(**r) for r in rows],
        )

    def downloads(self, date_from: date | None, date_to: date | None) -> DownloadsReport:
        start_day, end_day, start, end = resolve_range(date_from, date_to)
        rows = self.reports.first_opens(start, end)
        return DownloadsReport(
            data_available=bool(rows),
            note=DOWNLOADS_NOTE,
            date_from=start_day,
            date_to=end_day,
            total_first_opens=sum(r["first_opens"] for r in rows),
            series=[DownloadPoint(**r) for r in rows],
        )

    # ------------------------------------------------------------ insights
    def insights(self, days: int) -> DashboardInsights:
        today = datetime.now(timezone.utc).date()
        start_day = today - timedelta(days=days - 1)
        start = datetime.combine(start_day, time.min, tzinfo=timezone.utc)
        end = datetime.combine(today + timedelta(days=1), time.min, tzinfo=timezone.utc)
        r = self.reports

        referral_totals, referral_series = r.referral_activity(start, end)
        popular = r.filter_usage(start, end, "filter_applied", 5)
        return DashboardInsights(
            generated_at=datetime.now(timezone.utc),
            days=days,
            popular_filters=[FilterUsageRow(**row) for row in popular],
            recent_filters=[RecentFilter(**row) for row in r.recent_filters()],
            filter_usage=FilterUsageStats(**r.filter_event_totals()),
            registrations=[DailyCount(**row) for row in r.registrations_by_day(start, end)],
            activity=[DailyActivity(**row) for row in r.activity_by_day(start, end)],
            subscriptions=[DailySubscriptions(**row) for row in r.subscriptions_by_day(start, end)],
            referrals=ReferralActivity(**referral_totals, series=[DailyCount(**row) for row in referral_series]),
            alerts=self._alerts(),
        )

    def _alerts(self) -> list[DashboardAlert]:
        settings = self.app_settings.get()
        counts = self.reports.alert_counts()
        alerts: list[DashboardAlert] = []
        if settings["maintenance_mode"]:
            alerts.append(
                DashboardAlert(
                    kind="maintenance",
                    severity="warning",
                    message="Maintenance mode is ON: the app is told it is unavailable.",
                )
            )
        if settings["force_update"]:
            alerts.append(
                DashboardAlert(
                    kind="force_update",
                    severity="info",
                    message="Forced update is ON: app versions below the latest version must update.",
                )
            )
        for kind, key, text in (
            ("feedback", "open_feedback", "open feedback / support request(s) waiting"),
            ("filters_incomplete", "incomplete_filters", "filter(s) are missing an asset or thumbnail"),
            ("subscriptions_expiring", "expiring_subscriptions", "subscription(s) expire within 7 days"),
        ):
            if counts[key]:
                alerts.append(
                    DashboardAlert(kind=kind, severity="info", message=f"{counts[key]} {text}.", count=counts[key])
                )
        return alerts

    # ------------------------------------------------------------ analytics
    def filter_analytics(self, date_from: date | None, date_to: date | None) -> FilterAnalyticsReport:
        start_day, end_day, start, end = resolve_range(date_from, date_to)
        rows = []
        for row in self.reports.filter_analytics(start, end):
            views, applied = row["views"], row["applied"]
            rows.append(FilterAnalyticsRow(**row, apply_rate=round(applied / views, 4) if views else None))
        return FilterAnalyticsReport(
            date_from=start_day,
            date_to=end_day,
            totals={k: sum(getattr(row, k) for row in rows) for k in ("views", "applied", "captured")},
            rows=rows,
        )

    def trending(self, window_days: int, active_only: bool, limit: int) -> TrendingReport:
        event_type = "filter_applied"
        now = datetime.now(timezone.utc)
        start = now - timedelta(days=window_days)
        rows = self.reports.trending(
            start, now + timedelta(seconds=1), start - timedelta(days=window_days), event_type, active_only, limit
        )
        urls = {}
        if self.storage is not None and self.settings is not None:
            urls = sign_many(
                self.storage,
                self.settings.supabase_bucket_filter_previews,
                (row["thumbnail_path"] for row in rows),
                self.settings.signed_url_ttl_seconds,
            )
        return TrendingReport(
            window_days=window_days,
            event_type=event_type,
            rows=[TrendingFilter(**row, thumbnail_url=urls.get(row["thumbnail_path"])) for row in rows],
        )
