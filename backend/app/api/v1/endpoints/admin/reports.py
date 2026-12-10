from datetime import date
from typing import Annotated

from fastapi import APIRouter, Query

from app.api.deps import ReportServiceDep
from app.schemas.admin import (
    DashboardOut,
    DownloadsReport,
    FilterUsageReport,
    UsageReport,
    UserGrowthReport,
)
from app.schemas.common import Platform

router = APIRouter(tags=["admin: dashboard & reports"])

DateFrom = Annotated[date | None, Query(description="Inclusive, UTC. Default: 29 days before date_to")]
DateTo = Annotated[date | None, Query(description="Inclusive, UTC. Default: today")]


@router.get("/dashboard", response_model=DashboardOut, summary="Dashboard overview")
def dashboard(service: ReportServiceDep):
    return service.dashboard()


@router.get("/reports/usage", response_model=UsageReport, summary="Usage events per day")
def usage_report(
    service: ReportServiceDep,
    date_from: DateFrom = None,
    date_to: DateTo = None,
    event_type: Annotated[str | None, Query(max_length=50)] = None,
    platform: Platform | None = None,
):
    return service.usage(date_from, date_to, event_type, platform)


@router.get("/reports/filters", response_model=FilterUsageReport, summary="Most used filters")
def filter_usage_report(
    service: ReportServiceDep,
    date_from: DateFrom = None,
    date_to: DateTo = None,
    event_type: Annotated[str, Query(max_length=50)] = "filter_applied",
    limit: Annotated[int, Query(ge=1, le=200)] = 20,
):
    return service.filter_usage(date_from, date_to, event_type, limit)


@router.get("/reports/users", response_model=UserGrowthReport, summary="New registrations per day")
def user_growth_report(service: ReportServiceDep, date_from: DateFrom = None, date_to: DateTo = None):
    return service.user_growth(date_from, date_to)


@router.get(
    "/reports/downloads",
    response_model=DownloadsReport,
    summary="Download-related data (only what is actually recorded)",
)
def downloads_report(service: ReportServiceDep, date_from: DateFrom = None, date_to: DateTo = None):
    return service.downloads(date_from, date_to)
