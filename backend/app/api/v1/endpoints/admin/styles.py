"""Hairstyles (`/admin/hairstyles`) and Beards & Moustaches (`/admin/beard-styles`) management.

Both sections are the same routes bound to one `kind`, so they cannot drift apart. They sit on the admin router, so
`require_admin` (a verified, active `admin` profile) guards every one of them. Creating an item = uploading its GLB; the existing
`PUT /admin/filters/{id}/preview-image` attaches the realistic portrait. Nothing is created without a file, and nothing already
stored is created again (409 `duplicate_style` / `duplicate_model`).
"""

from typing import Annotated, Literal
from uuid import UUID

from fastapi import APIRouter, Query, Request, Response
from fastapi.concurrency import run_in_threadpool

from app.api.deps import AdminStyleServiceDep
from app.core.exceptions import AppError
from app.schemas.admin_bundled import BundledFilters
from app.schemas.admin_styles import AdminStyleOut, BeardStyle, ClassifyRequest, StyleStatus, StyleSummary, StyleUpdate
from app.schemas.common import Page
from app.services.bundled_filters import bundled_filters
from app.services.model_3d import MAX_BYTES as MAX_MODEL_BYTES
from app.utils.pagination import PageDep

Provider = Literal["custom_3d", "overlay_2d", "snap_lens", "model_3d"]


class ModelTooLargeError(AppError):
    status_code = 413
    code = "file_too_large"
    message = "The 3D model is too large."


async def _read_body(request: Request, limit: int) -> bytes:
    declared = request.headers.get("content-length")
    if declared and declared.isdigit() and int(declared) > limit:
        raise ModelTooLargeError()
    chunks: list[bytes] = []
    size = 0
    async for chunk in request.stream():
        size += len(chunk)
        if size > limit:
            raise ModelTooLargeError()
        chunks.append(chunk)
    return b"".join(chunks)


def _build(kind: Literal["hair", "beard"], prefix: str, tag: str) -> APIRouter:
    router = APIRouter(prefix=prefix, tags=[tag])
    noun = "hairstyle" if kind == "hair" else "beard / moustache"
    is_beard = kind == "beard"

    @router.get("/summary", response_model=StyleSummary, summary=f"Counts of {noun} styles, from the database")
    def summary(service: AdminStyleServiceDep):
        return service.summary(kind)

    if is_beard:

        @router.get("", response_model=Page[AdminStyleOut], summary="List beards and moustaches (any status)")
        def list_items(
            service: AdminStyleServiceDep,
            page: PageDep,
            style: BeardStyle | None = None,
            status: StyleStatus | None = None,
            provider: Provider | None = None,
            q: Annotated[str | None, Query(min_length=1, max_length=100)] = None,
        ):
            return service.list_items(kind, page, style=style, status=status, provider=provider, q=q)

        @router.post(
            "/upload-3d",
            response_model=AdminStyleOut,
            status_code=201,
            summary="Upload a GLB beard or moustache (created as a draft)",
            responses={409: {"description": "duplicate_style | duplicate_model"}, 422: {"description": "model_invalid | kind_mismatch"}},
        )
        async def upload(
            request: Request,
            service: AdminStyleServiceDep,
            filename: Annotated[str, Query(min_length=1, max_length=200)],
            style: Annotated[BeardStyle, Query(description="Beard or moustache")] = "beard",
            name: Annotated[str | None, Query(min_length=1, max_length=100)] = None,
        ):
            data = await _read_body(request, MAX_MODEL_BYTES)
            return await run_in_threadpool(service.upload_model, kind, data, filename=filename, name=name, style=style)

    else:

        @router.get("", response_model=Page[AdminStyleOut], summary="List hairstyles (any status)")
        def list_items(
            service: AdminStyleServiceDep,
            page: PageDep,
            status: StyleStatus | None = None,
            provider: Provider | None = None,
            q: Annotated[str | None, Query(min_length=1, max_length=100)] = None,
        ):
            return service.list_items(kind, page, status=status, provider=provider, q=q)

        @router.post(
            "/upload-3d",
            response_model=AdminStyleOut,
            status_code=201,
            summary="Upload a GLB hairstyle (created as a draft)",
            responses={409: {"description": "duplicate_style | duplicate_model"}, 422: {"description": "model_invalid | kind_mismatch"}},
        )
        async def upload(
            request: Request,
            service: AdminStyleServiceDep,
            filename: Annotated[str, Query(min_length=1, max_length=200)],
            name: Annotated[str | None, Query(min_length=1, max_length=100)] = None,
        ):
            data = await _read_body(request, MAX_MODEL_BYTES)
            return await run_in_threadpool(service.upload_model, kind, data, filename=filename, name=name)

    @router.get(
        "/unclassified",
        response_model=Page[AdminStyleOut],
        summary="Filters that have no hair/beard type yet (real filters added by hand)",
    )
    def list_unclassified(
        service: AdminStyleServiceDep,
        page: PageDep,
        status: StyleStatus | None = None,
        provider: Provider | None = None,
        q: Annotated[str | None, Query(min_length=1, max_length=100)] = None,
    ):
        return service.list_unclassified(page, status=status, provider=provider, q=q)

    @router.post(
        "/unclassified/{item_id}/classify",
        response_model=AdminStyleOut,
        summary=f"Mark a type-less filter as a {noun}",
        responses={409: {"description": "already_classified | duplicate_style"}},
    )
    def classify(item_id: UUID, service: AdminStyleServiceDep, body: ClassifyRequest | None = None):
        return service.classify(kind, item_id, body.style if body else None)

    @router.get("/{item_id}", response_model=AdminStyleOut, summary=f"Details of one {noun}")
    def get_item(item_id: UUID, service: AdminStyleServiceDep):
        return service.get(kind, item_id)

    @router.patch("/{item_id}", response_model=AdminStyleOut, summary=f"Edit the details of a {noun}")
    def update_item(item_id: UUID, body: StyleUpdate, service: AdminStyleServiceDep):
        return service.update(kind, item_id, body)

    @router.post(
        "/{item_id}/publish",
        response_model=AdminStyleOut,
        summary="Publish (make available in the app)",
        responses={422: {"description": "The model or its files are not ready"}},
    )
    def publish(item_id: UUID, service: AdminStyleServiceDep):
        return service.set_published(kind, item_id, True)

    @router.post("/{item_id}/unpublish", response_model=AdminStyleOut, summary="Unpublish (back to draft)")
    def unpublish(item_id: UUID, service: AdminStyleServiceDep):
        return service.set_published(kind, item_id, False)

    @router.delete(
        "/{item_id}",
        status_code=204,
        summary=f"Delete a {noun} and its stored files",
        responses={422: {"description": "confirmation_mismatch: confirm_name must equal the item's name"}},
    )
    def delete_item(
        item_id: UUID,
        service: AdminStyleServiceDep,
        confirm_name: Annotated[str, Query(min_length=1, max_length=100, description="The exact name of the item")],
    ) -> Response:
        service.delete(kind, item_id, confirm_name)
        return Response(status_code=204)

    return router


hairstyles_router = _build("hair", "/hairstyles", "admin: hairstyles")
beard_styles_router = _build("beard", "/beard-styles", "admin: beards & moustaches")


bundled_router = APIRouter(prefix="/bundled-filters", tags=["admin: built-in app looks"])


@bundled_router.get("", response_model=BundledFilters, summary="Looks built into the Flutter app (not stored in the database)")
def built_in_looks():
    return bundled_filters()
