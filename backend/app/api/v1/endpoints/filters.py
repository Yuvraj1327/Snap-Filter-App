from typing import Annotated
from uuid import UUID

from fastapi import APIRouter, Query

from app.api.deps import CatalogServiceDep, CurrentUserDep
from app.schemas.catalog import FilterAssetAccess, FilterPreview, FilterSummary, Provider
from app.schemas.common import Page
from app.utils.pagination import PageDep

router = APIRouter(prefix="/filters", tags=["filters"])


@router.get(
    "",
    response_model=Page[FilterSummary],
    summary="List available filters",
    description="Active filters in active categories, ordered by category then position. "
    "This is the list the customer app shows.",
)
def list_filters(
    _: CurrentUserDep,
    service: CatalogServiceDep,
    page: PageDep,
    category_id: UUID | None = None,
    q: Annotated[
        str | None, Query(min_length=1, max_length=100, description="Search name/description/category")
    ] = None,
    provider: Annotated[Provider | None, Query(description="Only filters run by this engine")] = None,
) -> Page[FilterSummary]:
    return service.list_filters(page, category_id=category_id, q=q, provider=provider)


@router.get(
    "/featured",
    response_model=list[FilterSummary],
    summary="Featured filters",
    description="Active, featured filters in active categories, in the order the admin chose.",
)
def featured_filters(_: CurrentUserDep, service: CatalogServiceDep) -> list[FilterSummary]:
    return service.featured()


@router.get("/search", response_model=Page[FilterSummary], summary="Search filters")
def search_filters(
    _: CurrentUserDep,
    service: CatalogServiceDep,
    page: PageDep,
    q: Annotated[str, Query(min_length=2, max_length=100)],
    category_id: UUID | None = None,
) -> Page[FilterSummary]:
    return service.list_filters(page, category_id=category_id, q=q)


@router.get("/{filter_id}", response_model=FilterSummary, summary="Filter details")
def get_filter(filter_id: UUID, _: CurrentUserDep, service: CatalogServiceDep) -> FilterSummary:
    return service.get_filter(filter_id)


@router.get(
    "/{filter_id}/preview",
    response_model=FilterPreview,
    summary="Preview information (signed thumbnail / preview image URLs)",
)
def get_preview(filter_id: UUID, _: CurrentUserDep, service: CatalogServiceDep) -> FilterPreview:
    return service.preview(filter_id)


@router.get(
    "/{filter_id}/asset",
    response_model=FilterAssetAccess,
    summary="Short-lived signed URL for the AR filter asset",
)
def get_asset_access(filter_id: UUID, _: CurrentUserDep, service: CatalogServiceDep) -> FilterAssetAccess:
    return service.asset_access(filter_id)
