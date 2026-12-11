"""Admin management of categories, filters and filter assets.

Every method here is reached only through the admin router (`require_admin`).
"""

import logging
import re
import uuid
from pathlib import Path
from uuid import UUID

from psycopg import Connection

from app.config import Settings
from app.core.exceptions import AppError, ConflictError, NotFoundError, UnprocessableError
from app.integrations.storage import StorageClient
from app.repositories.base import Row
from app.repositories.catalog import CategoryRepository, FilterRepository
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
from app.services.media import sign_many
from app.utils.pagination import PageParams

logger = logging.getLogger(__name__)

# File part of a storage path: starts alphanumeric, no slashes or spaces.
_FILE_RE = re.compile(r"^[A-Za-z0-9][A-Za-z0-9._-]{0,200}$")
_PATH_FIELDS = ("asset_path", "thumbnail_path", "preview_path")


class AdminCatalogService:
    def __init__(self, conn: Connection[Row], storage: StorageClient, settings: Settings) -> None:
        self.categories = CategoryRepository(conn)
        self.filters = FilterRepository(conn)
        self.storage = storage
        self.settings = settings

    def _bucket_for(self, field: str) -> str:
        return (
            self.settings.supabase_bucket_filter_assets
            if field in ("asset_path", "asset")
            else self.settings.supabase_bucket_filter_previews
        )

    # ======================= categories =======================
    def list_categories(self, page: PageParams, is_active: bool | None) -> Page[AdminCategoryOut]:
        rows, total = self.categories.list_all(is_active, page.page_size, page.offset)
        return Page(items=[AdminCategoryOut(**r) for r in rows], total=total, page=page.page, page_size=page.page_size)

    def get_category(self, category_id: UUID) -> AdminCategoryOut:
        row = self.categories.get(category_id)
        if row is None:
            raise NotFoundError("Category not found.", code="category_not_found")
        return AdminCategoryOut(**row)

    def create_category(self, body: CategoryCreate) -> AdminCategoryOut:
        if self.categories.name_taken(body.name):
            raise ConflictError("A category with this name already exists.", code="category_name_taken")
        new_id = self.categories.create(body.name, body.description, body.sort_order)
        return self.get_category(new_id)

    def update_category(self, category_id: UUID, body: CategoryUpdate) -> AdminCategoryOut:
        self.get_category(category_id)
        values = body.model_dump(exclude_unset=True)
        if values.get("name") is None:
            values.pop("name", None)
        if values.get("sort_order") is None:
            values.pop("sort_order", None)
        if "name" in values and self.categories.name_taken(values["name"], exclude_id=category_id):
            raise ConflictError("A category with this name already exists.", code="category_name_taken")
        if values:
            self.categories.update(category_id, values)
        return self.get_category(category_id)

    def set_category_active(self, category_id: UUID, active: bool) -> AdminCategoryOut:
        self.get_category(category_id)
        self.categories.set_active(category_id, active)
        return self.get_category(category_id)

    def delete_category(self, category_id: UUID) -> None:
        self.get_category(category_id)
        if self.categories.filter_count(category_id) > 0:
            raise ConflictError("Move or delete this category's filters first.", code="category_not_empty")
        self.categories.delete(category_id)

    # ======================= filters =======================
    def _to_out(self, rows: list[Row]) -> list[AdminFilterOut]:
        urls = sign_many(
            self.storage,
            self.settings.supabase_bucket_filter_previews,
            (r["thumbnail_path"] for r in rows),
            self.settings.signed_url_ttl_seconds,
        )
        return [AdminFilterOut(**r, thumbnail_url=urls.get(r["thumbnail_path"])) for r in rows]

    def list_filters(
        self,
        page: PageParams,
        *,
        category_id: UUID | None,
        is_active: bool | None,
        q: str | None,
        is_featured: bool | None = None,
        missing_files: bool = False,
    ) -> Page[AdminFilterOut]:
        rows, total = self.filters.list_all(
            category_id=category_id,
            is_active=is_active,
            q=q,
            limit=page.page_size,
            offset=page.offset,
            is_featured=is_featured,
            missing_files=missing_files,
        )
        return Page(items=self._to_out(rows), total=total, page=page.page, page_size=page.page_size)

    def _row(self, filter_id: UUID) -> Row:
        row = self.filters.get(filter_id)
        if row is None:
            raise NotFoundError("Filter not found.", code="filter_not_found")
        return row

    def get_filter(self, filter_id: UUID) -> AdminFilterOut:
        return self._to_out([self._row(filter_id)])[0]

    def _require_category(self, category_id: UUID) -> None:
        if self.categories.get(category_id) is None:
            raise UnprocessableError("The category does not exist.", code="category_not_found")

    def create_filter(self, body: FilterCreate) -> AdminFilterOut:
        self._require_category(body.category_id)
        new_id = self.filters.create(body.category_id, body.name, body.description, body.sort_order)
        return self.get_filter(new_id)

    def _validate_path(self, filter_id: UUID, field: str, path: str) -> None:
        prefix = f"{filter_id}/"
        if not path.startswith(prefix) or not _FILE_RE.match(path[len(prefix) :]):
            raise UnprocessableError(f"{field} must look like '{prefix}<file name>'.", code="invalid_asset_path")
        if not self.storage.exists(self._bucket_for(field), path):
            raise UnprocessableError(
                f"No uploaded file found at {field} '{path}'. Upload it first.", code="asset_not_uploaded"
            )

    def update_filter(self, filter_id: UUID, body: FilterUpdate) -> AdminFilterOut:
        current = self._row(filter_id)
        values = body.model_dump(exclude_unset=True)
        for required in ("name", "category_id", "sort_order"):
            if required in values and values[required] is None:
                values.pop(required)

        if "category_id" in values:
            self._require_category(values["category_id"])

        for field in _PATH_FIELDS:
            if field in values and values[field] is not None and values[field] != current[field]:
                self._validate_path(filter_id, field, values[field])

        # An active filter must keep its asset and thumbnail.
        if current["is_active"]:
            for field in ("asset_path", "thumbnail_path"):
                if field in values and values[field] is None:
                    raise UnprocessableError(f"Disable the filter before clearing {field}.", code="filter_not_ready")

        if values:
            self.filters.update(filter_id, values)

        # Replaced files are no longer referenced: remove them (best effort).
        for field in _PATH_FIELDS:
            old = current[field]
            if old and field in values and values[field] != old:
                self._remove_quietly(self._bucket_for(field), [old])
        return self.get_filter(filter_id)

    def set_filter_active(self, filter_id: UUID, active: bool) -> AdminFilterOut:
        row = self._row(filter_id)
        if active and not (row["asset_path"] and row["thumbnail_path"]):
            raise UnprocessableError(
                "A filter needs an uploaded asset and thumbnail before it can be enabled.",
                code="filter_not_ready",
            )
        self.filters.set_active(filter_id, active)
        return self.get_filter(filter_id)

    def delete_filter(self, filter_id: UUID) -> None:
        row = self._row(filter_id)
        self.filters.delete(filter_id)
        for field in _PATH_FIELDS:
            if row[field]:
                self._remove_quietly(self._bucket_for(field), [row[field]])

    # ======================= featured =======================
    def list_featured(self) -> list[FeaturedFilterOut]:
        rows = self.filters.list_featured()
        urls = sign_many(
            self.storage,
            self.settings.supabase_bucket_filter_previews,
            (r["thumbnail_path"] for r in rows),
            self.settings.signed_url_ttl_seconds,
        )
        return [FeaturedFilterOut(**r, thumbnail_url=urls.get(r["thumbnail_path"])) for r in rows]

    def feature_filter(self, filter_id: UUID, body: FeaturedUpdate) -> AdminFilterOut:
        row = self._row(filter_id)
        if not row["is_active"]:
            raise UnprocessableError(
                "Only an active filter can be featured. Enable it first.", code="filter_not_active"
            )
        self.filters.set_featured(filter_id, True, body.featured_order)
        return self.get_filter(filter_id)

    def unfeature_filter(self, filter_id: UUID) -> AdminFilterOut:
        self._row(filter_id)
        self.filters.set_featured(filter_id, False)
        return self.get_filter(filter_id)

    def create_upload_url(self, filter_id: UUID, body: UploadUrlRequest) -> UploadUrlOut:
        self._row(filter_id)
        name = re.sub(r"[^A-Za-z0-9._-]", "_", Path(body.filename).name).lstrip(".-_")
        if not name or len(name) > 100:
            raise UnprocessableError("Invalid file name.", code="invalid_filename")
        path = f"{filter_id}/{body.kind}-{uuid.uuid4().hex[:8]}-{name}"
        bucket = self._bucket_for(body.kind)
        signed = self.storage.create_upload_url(bucket, path)
        return UploadUrlOut(bucket=bucket, path=path, upload_url=signed.upload_url, token=signed.token)

    def _remove_quietly(self, bucket: str, paths: list[str]) -> None:
        try:
            self.storage.remove(bucket, paths)
        except AppError as exc:
            logger.warning("Could not remove %s from %s: %s", paths, bucket, exc.code)
