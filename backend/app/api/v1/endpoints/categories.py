from uuid import UUID

from fastapi import APIRouter

from app.api.deps import CatalogServiceDep, CurrentUserDep
from app.schemas.catalog import CategoryOut, FilterSummary
from app.schemas.common import Page
from app.utils.pagination import PageDep

router = APIRouter(prefix="/categories", tags=["categories"])


@router.get("", response_model=Page[CategoryOut], summary="List active categories")
def list_categories(_: CurrentUserDep, service: CatalogServiceDep, page: PageDep) -> Page[CategoryOut]:
    return service.list_categories(page)


@router.get("/{category_id}", response_model=CategoryOut, summary="Category details")
def get_category(category_id: UUID, _: CurrentUserDep, service: CatalogServiceDep) -> CategoryOut:
    return service.get_category(category_id)


@router.get(
    "/{category_id}/filters", response_model=Page[FilterSummary], summary="Active filters in a category"
)
def category_filters(
    category_id: UUID, _: CurrentUserDep, service: CatalogServiceDep, page: PageDep
) -> Page[FilterSummary]:
    return service.category_filters(category_id, page)
