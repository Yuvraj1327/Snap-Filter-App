"""Read-only aggregate queries for the admin dashboard and reports.

Only data the system really records is reported: profiles, subscriptions, filters
and `usage_events`. Nothing here estimates or invents download numbers.
"""

from datetime import datetime
from typing import Any

from app.repositories.base import Repository, Row

_VALID_SUB = "status in ('active', 'cancelled') and starts_at <= now() and expires_at > now()"
_VALID_SUB_S = "s.status in ('active', 'cancelled') and s.starts_at <= now() and s.expires_at > now()"


class ReportRepository(Repository):
    # ---- dashboard ----
    def user_stats(self) -> Row:
        return self.one(
            """select count(*) as total,
                      count(*) filter (where is_active) as active,
                      count(*) filter (where role = 'admin') as admins,
                      count(*) filter (where created_at >= now() - interval '7 days') as new_last_7_days,
                      count(*) filter (where created_at >= now() - interval '30 days') as new_last_30_days
               from public.profiles"""
        )

    def subscription_totals(self) -> Row:
        return self.one(
            f"""select count(*) as total_records,
                       count(*) filter (where {_VALID_SUB}) as active_now,
                       count(*) filter (where {_VALID_SUB} and expires_at < now() + interval '7 days') as expiring_in_7_days
                from public.user_subscriptions"""
        )

    def subscribers_by_plan(self) -> list[Row]:
        return self.all(
            f"""select p.id as plan_id, p.name as plan_name,
                       count(s.id) filter (where {_VALID_SUB_S}) as active_subscribers
                from public.subscription_plans p
                left join public.user_subscriptions s on s.plan_id = p.id
                group by p.id, p.name, p.sort_order order by p.sort_order, p.name"""
        )

    def catalog_stats(self) -> Row:
        return self.one(
            """select (select count(*) from public.filter_categories) as categories_total,
                      (select count(*) from public.filter_categories where is_active) as categories_active,
                      (select count(*) from public.filters) as filters_total,
                      (select count(*) from public.filters where is_active) as filters_active"""
        )

    def usage_overview(self) -> Row:
        return self.one(
            """select count(*) filter (where created_at >= now() - interval '7 days') as events_last_7_days,
                      count(*) filter (where created_at >= now() - interval '30 days') as events_last_30_days,
                      count(distinct user_id) filter (where created_at >= now() - interval '7 days') as active_users_last_7_days,
                      count(distinct user_id) filter (where created_at >= now() - interval '30 days') as active_users_last_30_days
               from public.usage_events where created_at >= now() - interval '30 days'"""
        )

    def top_event_types(self, limit: int = 5) -> list[Row]:
        return self.all(
            """select event_type, count(*) as events from public.usage_events
               where created_at >= now() - interval '30 days'
               group by event_type order by events desc, event_type limit %s""",
            [limit],
        )

    def has_events(self, event_type: str) -> bool:
        return bool(
            self.scalar("select exists (select 1 from public.usage_events where event_type = %s)", [event_type])
        )

    # ---- reports (range is [start, end) in UTC) ----
    def usage_series(self, start: datetime, end: datetime, event_type: str | None, platform: str | None) -> list[Row]:
        params: list[Any] = [start, end]
        extra = ""
        if event_type:
            extra += " and event_type = %s"
            params.append(event_type)
        if platform:
            extra += " and platform = %s"
            params.append(platform)
        return self.all(
            f"""select (created_at at time zone 'UTC')::date as day, event_type,
                       count(*) as events, count(distinct user_id) as unique_users
                from public.usage_events where created_at >= %s and created_at < %s{extra}
                group by 1, 2 order by 1, 2""",
            params,
        )

    def usage_totals(self, start: datetime, end: datetime, event_type: str | None, platform: str | None) -> Row:
        params: list[Any] = [start, end]
        extra = ""
        if event_type:
            extra += " and event_type = %s"
            params.append(event_type)
        if platform:
            extra += " and platform = %s"
            params.append(platform)
        return self.one(
            f"""select count(*) as total_events, count(distinct user_id) as unique_users
                from public.usage_events where created_at >= %s and created_at < %s{extra}""",
            params,
        )

    def filter_usage(self, start: datetime, end: datetime, event_type: str, limit: int) -> list[Row]:
        return self.all(
            """select f.id as filter_id, f.name as filter_name, count(*) as events, count(distinct e.user_id) as unique_users
               from public.usage_events e join public.filters f on f.id = e.filter_id
               where e.created_at >= %s and e.created_at < %s and e.event_type = %s
               group by f.id, f.name order by events desc, f.name limit %s""",
            [start, end, event_type, limit],
        )

    def registrations_by_day(self, start: datetime, end: datetime) -> list[Row]:
        return self.all(
            """select (created_at at time zone 'UTC')::date as day, count(*) as count
               from public.profiles where created_at >= %s and created_at < %s group by 1 order by 1""",
            [start, end],
        )

    def first_opens(self, start: datetime, end: datetime) -> list[Row]:
        return self.all(
            """select (created_at at time zone 'UTC')::date as day, platform::text as platform, count(*) as first_opens
               from public.usage_events
               where event_type = 'first_open' and created_at >= %s and created_at < %s
               group by 1, 2 order by 1, 2""",
            [start, end],
        )

    # ---- dashboard insights / analytics (all derived from stored rows) ----
    def recent_filters(self, limit: int = 5) -> list[Row]:
        return self.all(
            """select f.id, f.name, c.name as category_name, f.is_active, f.created_at
               from public.filters f join public.filter_categories c on c.id = f.category_id
               order by f.created_at desc, f.id limit %s""",
            [limit],
        )

    def filter_event_totals(self) -> Row:
        def count(event: str, days: int) -> str:
            return f"count(*) filter (where event_type = '{event}' and created_at >= now() - interval '{days} days')"

        return self.one(
            f"""select {count("filter_viewed", 7)} as views_last_7_days,
                       {count("filter_applied", 7)} as applied_last_7_days,
                       {count("photo_captured", 7)} as captured_last_7_days,
                       {count("filter_viewed", 30)} as views_last_30_days,
                       {count("filter_applied", 30)} as applied_last_30_days,
                       {count("photo_captured", 30)} as captured_last_30_days
                from public.usage_events where created_at >= now() - interval '30 days'"""
        )

    def activity_by_day(self, start: datetime, end: datetime) -> list[Row]:
        return self.all(
            """select (created_at at time zone 'UTC')::date as day, count(*) as events,
                      count(distinct user_id) as active_users
               from public.usage_events where created_at >= %s and created_at < %s group by 1 order by 1""",
            [start, end],
        )

    def subscriptions_by_day(self, start: datetime, end: datetime) -> list[Row]:
        return self.all(
            """select (created_at at time zone 'UTC')::date as day, count(*) as new_subscriptions
               from public.user_subscriptions where created_at >= %s and created_at < %s group by 1 order by 1""",
            [start, end],
        )

    def referral_activity(self, start: datetime, end: datetime) -> tuple[Row, list[Row]]:
        totals = self.one(
            """select count(*) as total,
                      count(*) filter (where created_at >= now() - interval '7 days') as last_7_days,
                      count(*) filter (where created_at >= now() - interval '30 days') as last_30_days
               from public.referrals"""
        )
        series = self.all(
            """select (created_at at time zone 'UTC')::date as day, count(*) as count
               from public.referrals where created_at >= %s and created_at < %s group by 1 order by 1""",
            [start, end],
        )
        return totals, series

    def alert_counts(self) -> Row:
        return self.one(
            """select (select count(*) from public.feedback where status = 'open') as open_feedback,
                      (select count(*) from public.filters
                        where asset_path is null or thumbnail_path is null) as incomplete_filters,
                      (select count(*) from public.user_subscriptions
                        where status in ('active', 'cancelled') and starts_at <= now()
                          and expires_at > now() and expires_at < now() + interval '7 days') as expiring_subscriptions"""
        )

    def filter_analytics(self, start: datetime, end: datetime) -> list[Row]:
        """One row per filter, including filters with no events in the range."""
        return self.all(
            """select f.id as filter_id, f.name as filter_name, c.name as category_name, f.is_active,
                      count(*) filter (where e.event_type = 'filter_viewed') as views,
                      count(*) filter (where e.event_type = 'filter_applied') as applied,
                      count(*) filter (where e.event_type = 'photo_captured') as captured,
                      count(distinct e.user_id) as unique_users
               from public.filters f
               join public.filter_categories c on c.id = f.category_id
               left join public.usage_events e
                      on e.filter_id = f.id and e.created_at >= %s and e.created_at < %s
               group by f.id, f.name, c.name, f.is_active
               order by applied desc, views desc, f.name""",
            [start, end],
        )

    def trending(
        self, start: datetime, end: datetime, prev_start: datetime, event_type: str, active_only: bool, limit: int
    ) -> list[Row]:
        return self.all(
            f"""select f.id as filter_id, f.name as filter_name, c.name as category_name, f.thumbnail_path,
                       f.is_active, f.is_featured,
                       count(*) filter (where e.created_at >= %s and e.created_at < %s) as events,
                       count(*) filter (where e.created_at >= %s and e.created_at < %s) as previous_events,
                       count(distinct e.user_id) filter (where e.created_at >= %s and e.created_at < %s) as unique_users
                from public.usage_events e
                join public.filters f on f.id = e.filter_id
                join public.filter_categories c on c.id = f.category_id
                where e.event_type = %s and e.created_at >= %s and e.created_at < %s
                  {"and f.is_active and c.is_active" if active_only else ""}
                group by f.id, f.name, c.name, f.thumbnail_path, f.is_active, f.is_featured
                having count(*) filter (where e.created_at >= %s and e.created_at < %s) > 0
                order by events desc, unique_users desc, f.name limit %s""",
            [start, end, prev_start, start, start, end, event_type, prev_start, end, start, end, limit],
        )
