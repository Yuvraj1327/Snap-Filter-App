from typing import Annotated
from uuid import UUID

from fastapi import APIRouter, Query, Response

from app.api.deps import AdminCatalogServiceDep
from app.schemas.admin_extra import FeaturedFilterOut, FeaturedUpdate
from app.schemas.catalog import (
    AdminCategoryOut,
    AdminFilterOut,
    CategoryCreate,
    CategoryUpdate,
    FilterCreate,
    FilterUpdate,
    UploadUrlOut,
    UploadUrlRequest,
)
from app.schemas.common import Page
from app.utils.pagination import PageDep

router = APIRouter(tags=["admin: filters"])

# ----------------------------------------------------------------- categories


@router.get("/categories", response_model=Page[AdminCategoryOut], summary="List all categories")
def list_categories(service: AdminCatalogServiceDep, page: PageDep, is_active: bool | None = None):
    return service.list_categories(page, is_active)


@router.post("/categories", response_model=AdminCategoryOut, status_code=201, summary="Create a category")
def create_category(body: CategoryCreate, service: AdminCatalogServiceDep):
    return service.create_category(body)


@router.get("/categories/{category_id}", response_model=AdminCategoryOut, summary="Category details")
def get_category(category_id: UUID, service: AdminCatalogServiceDep):
    return service.get_category(category_id)


@router.patch("/categories/{category_id}", response_model=AdminCategoryOut, summary="Edit a category")
def update_category(category_id: UUID, body: CategoryUpdate, service: AdminCatalogServiceDep):
    return service.update_category(category_id, body)


@router.post("/categories/{category_id}/enable", response_model=AdminCategoryOut, summary="Enable a category")
def enable_category(category_id: UUID, service: AdminCatalogServiceDep):
    return service.set_category_active(category_id, True)


@router.post("/categories/{category_id}/disable", response_model=AdminCategoryOut, summary="Disable a category")
def disable_category(category_id: UUID, service: AdminCatalogServiceDep):
    return service.set_category_active(category_id, False)


@router.delete(
    "/categories/{category_id}",
    status_code=204,
    summary="Delete an empty category",
    responses={409: {"description": "The category still contains filters"}},
)
def delete_category(category_id: UUID, service: AdminCatalogServiceDep) -> Response:
    service.delete_category(category_id)
    return Response(status_code=204)


# ----------------------------------------------------------------- filters


@router.get("/filters", response_model=Page[AdminFilterOut], summary="List all filters (any status)")
def list_filters(
    service: AdminCatalogServiceDep,
    page: PageDep,
    category_id: UUID | None = None,
    is_active: bool | None = None,
    q: Annotated[str | None, Query(min_length=1, max_length=100)] = None,
    is_featured: bool | None = None,
    missing_files: Annotated[bool, Query(description="Only filters lacking an asset, thumbnail or preview")] = False,
):
    return service.list_filters(
        page, category_id=category_id, is_active=is_active, q=q, is_featured=is_featured, missing_files=missing_files
    )


@router.post(
    "/filters",
    response_model=AdminFilterOut,
    status_code=201,
    summary="Create a filter (inactive until assets are attached and it is enabled)",
)
def create_filter(body: FilterCreate, service: AdminCatalogServiceDep):
    return service.create_filter(body)


@router.get("/filters/{filter_id}", response_model=AdminFilterOut, summary="Filter details incl. asset paths")
def get_filter(filter_id: UUID, service: AdminCatalogServiceDep):
    return service.get_filter(filter_id)


@router.patch(
    "/filters/{filter_id}",
    response_model=AdminFilterOut,
    summary="Edit filter metadata and asset paths",
    description="Paths must be '<filter_id>/<file>' and the file must already be uploaded.",
)
def update_filter(filter_id: UUID, body: FilterUpdate, service: AdminCatalogServiceDep):
    return service.update_filter(filter_id, body)


@router.post(
    "/filters/{filter_id}/enable",
    response_model=AdminFilterOut,
    summary="Make a filter available in the customer app",
    responses={422: {"description": "The filter has no asset/thumbnail yet"}},
)
def enable_filter(filter_id: UUID, service: AdminCatalogServiceDep):
    return service.set_filter_active(filter_id, True)


@router.post(
    "/filters/{filter_id}/disable", response_model=AdminFilterOut, summary="Hide a filter from the customer app"
)
def disable_filter(filter_id: UUID, service: AdminCatalogServiceDep):
    return service.set_filter_active(filter_id, False)


@router.delete("/filters/{filter_id}", status_code=204, summary="Delete a filter and its stored files")
def delete_filter(filter_id: UUID, service: AdminCatalogServiceDep) -> Response:
    service.delete_filter(filter_id)
    return Response(status_code=204)


@router.post(
    "/filters/{filter_id}/uploads",
    response_model=UploadUrlOut,
    summary="Get a signed URL to upload an asset, thumbnail or preview",
    description="Upload the file straight to `upload_url` (PUT, multipart/form-data field `file`, as the "
    "Supabase JS `uploadToSignedUrl` does). Then PATCH the filter with the returned `path`.",
)
def create_upload_url(filter_id: UUID, body: UploadUrlRequest, service: AdminCatalogServiceDep):
    return service.create_upload_url(filter_id, body)


# ----------------------------------------------------------------- featured


@router.get("/featured-filters", response_model=list[FeaturedFilterOut], summary="Featured filters in display order")
def list_featured(service: AdminCatalogServiceDep):
    return service.list_featured()


@router.put(
    "/featured-filters/{filter_id}",
    response_model=AdminFilterOut,
    summary="Feature a filter, or change its position",
    responses={422: {"description": "Only active filters can be featured"}},
)
def feature_filter(filter_id: UUID, body: FeaturedUpdate, service: AdminCatalogServiceDep):
    return service.feature_filter(filter_id, body)


@router.delete("/featured-filters/{filter_id}", response_model=AdminFilterOut, summary="Stop featuring a filter")
def unfeature_filter(filter_id: UUID, service: AdminCatalogServiceDep):
    return service.unfeature_filter(filter_id)
