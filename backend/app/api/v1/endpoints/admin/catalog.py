from typing import Annotated, Literal
from uuid import UUID

from fastapi import APIRouter, Query, Request, Response
from fastapi.concurrency import run_in_threadpool

from app.api.deps import AdminCatalogServiceDep
from app.core.exceptions import AppError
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
from app.services.filter_imaging import MAX_UPLOAD_BYTES
from app.services.model_3d import MAX_BYTES as MAX_MODEL_BYTES
from app.services.preview_photo import MAX_PHOTO_BYTES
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


class PayloadTooLargeError(AppError):
    status_code = 413
    code = "file_too_large"
    message = "The picture is too large."


@router.post(
    "/filters/auto",
    response_model=AdminFilterOut,
    status_code=201,
    summary="Upload a filter picture: detected, aligned and optimised automatically",
    description="Send the PNG/WebP picture as the raw request body (`Content-Type: image/png` or "
    "`image/webp`). The backend detects hair/beard, crops the transparent padding, optimises the "
    "picture, generates the thumbnail, a preview and the alignment metadata, and creates the filter "
    "INACTIVE. Publish it with `POST /filters/{id}/enable`. Nothing technical is entered by the admin.",
    responses={422: {"description": "The picture cannot be used (no transparency, wrong format, ...)"}},
)
async def auto_create_filter(
    request: Request,
    service: AdminCatalogServiceDep,
    filename: Annotated[str, Query(min_length=1, max_length=200, description="Original file name")],
    name: Annotated[str | None, Query(min_length=1, max_length=100)] = None,
    kind: Annotated[Literal["hair", "beard"] | None, Query(description="Override the detected type")] = None,
):
    declared = request.headers.get("content-length")
    if declared and declared.isdigit() and int(declared) > MAX_UPLOAD_BYTES:
        raise PayloadTooLargeError()
    chunks: list[bytes] = []
    size = 0
    async for chunk in request.stream():
        size += len(chunk)
        if size > MAX_UPLOAD_BYTES:
            raise PayloadTooLargeError()
        chunks.append(chunk)
    data = b"".join(chunks)
    return await run_in_threadpool(service.auto_create_filter, data, filename=filename, name=name, kind=kind)


class ModelTooLargeError(AppError):
    status_code = 413
    code = "file_too_large"
    message = "The 3D model is too large."


@router.post(
    "/filters/auto-3d",
    response_model=AdminFilterOut,
    status_code=201,
    summary="Upload a GLB hairstyle/beard: validated, measured and fitted automatically",
    description="Send the binary `.glb` as the raw request body (`Content-Type: model/gltf-binary`). The backend validates it "
    "(structure, textures, budgets), measures it against the fitting template, derives the fit profile, draws a thumbnail and a "
    "preview and creates a custom 3D filter INACTIVE. It can be published (`POST /filters/{id}/enable`) only when the analysis is "
    "`ok`. `kind` selects Hairstyles or Beards and is checked against the model's shape. No offsets or rotations are entered.",
    responses={422: {"description": "model_invalid | kind_mismatch | not a GLB"}},
)
async def auto_create_3d_filter(
    request: Request,
    service: AdminCatalogServiceDep,
    filename: Annotated[str, Query(min_length=1, max_length=200, description="Original file name")],
    kind: Annotated[Literal["hair", "beard"], Query(description="Hairstyles (hair) or Beards (beard)")],
    name: Annotated[str | None, Query(min_length=1, max_length=100)] = None,
):
    declared = request.headers.get("content-length")
    if declared and declared.isdigit() and int(declared) > MAX_MODEL_BYTES:
        raise ModelTooLargeError()
    chunks: list[bytes] = []
    size = 0
    async for chunk in request.stream():
        size += len(chunk)
        if size > MAX_MODEL_BYTES:
            raise ModelTooLargeError()
        chunks.append(chunk)
    data = b"".join(chunks)
    return await run_in_threadpool(service.auto_create_3d_filter, data, filename=filename, kind=kind, name=name)


class PhotoTooLargeError(AppError):
    status_code = 413
    code = "file_too_large"
    message = "The picture is too large."


@router.put(
    "/filters/{filter_id}/preview-image",
    response_model=AdminFilterOut,
    summary="Replace the preview picture (a realistic human portrait) of a filter",
    description="Send the PNG, JPEG or WebP picture as the raw request body. It is cropped to a square, optimised to WebP (a grid "
    "thumbnail and a larger preview) and stored in the previews bucket. Only the thumbnail and preview change: the filter's 3D model or "
    "2D picture, its alignment and whether it is published are untouched, and the picture is never used as the live effect.",
    responses={404: {"description": "No such filter"}, 413: {"description": "Picture too large"}, 422: {"description": "Not a usable picture"}},
)
async def set_preview_image(filter_id: UUID, request: Request, service: AdminCatalogServiceDep):
    declared = request.headers.get("content-length")
    if declared and declared.isdigit() and int(declared) > MAX_PHOTO_BYTES:
        raise PhotoTooLargeError()
    chunks: list[bytes] = []
    size = 0
    async for chunk in request.stream():
        size += len(chunk)
        if size > MAX_PHOTO_BYTES:
            raise PhotoTooLargeError()
        chunks.append(chunk)
    return await run_in_threadpool(service.set_preview_image, filter_id, b"".join(chunks))


@router.post(
    "/filters/{filter_id}/reprocess",
    response_model=AdminFilterOut,
    summary="Rebuild the optimised files and placement from the stored original",
    description="Reads the untouched upload from the private originals bucket and regenerates the asset, "
    "thumbnail, preview and placement. The original is never modified; name, category and availability are "
    "kept. A type that was confirmed (or is live) is kept unless `kind` says otherwise.",
    responses={422: {"description": "`no_original`: the filter was not created by the automatic upload"}},
)
async def reprocess_filter(
    filter_id: UUID,
    service: AdminCatalogServiceDep,
    kind: Annotated[Literal["hair", "beard"] | None, Query(description="Force the type")] = None,
):
    return await run_in_threadpool(service.reprocess_filter, filter_id, kind)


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
