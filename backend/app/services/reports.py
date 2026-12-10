"""Admin dashboard and report assembly.

Reports reflect only what is stored. In particular, app downloads are not measured
by this system: see `downloads_report`.
"""

from datetime import date, datetime, time, timedelta, timezone

from psycopg import Connection

from app.core.exceptions import UnprocessableError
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
    def __init__(self, conn: Connection[Row]) -> None:
        self.reports = ReportRepository(conn)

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
