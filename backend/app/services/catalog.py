"""Customer-facing filter and category browsing.

Only ACTIVE filters in ACTIVE categories are ever returned; inactive ones behave
as if they do not exist (404), matching the storage policies from Step 2.
"""

import logging
from uuid import UUID

from psycopg import Connection

from app.config import Settings
from app.core.exceptions import NotFoundError
from app.integrations.storage import StorageClient
from app.repositories.base import Row
from app.repositories.catalog import CategoryRepository, FilterRepository
from app.schemas.catalog import CategoryOut, FilterAssetAccess, FilterPreview, FilterSummary
from app.schemas.common import Page
from app.services.filter_placement import validate_placement
from app.services.media import sign_many
from app.utils.pagination import PageParams

logger = logging.getLogger(__name__)


class CatalogService:
    def __init__(self, conn: Connection[Row], storage: StorageClient, settings: Settings) -> None:
        self.filters = FilterRepository(conn)
        self.categories = CategoryRepository(conn)
        self.storage = storage
        self.settings = settings

    # ---- filters ----
    def _summaries(self, rows: list[Row]) -> list[FilterSummary]:
        urls = sign_many(
            self.storage,
            self.settings.supabase_bucket_filter_previews,
            (r["thumbnail_path"] for r in rows),
            self.settings.signed_url_ttl_seconds,
        )
        return [
            FilterSummary(**self._safe_placement(r), model=self._public_model(r), thumbnail_url=urls.get(r["thumbnail_path"]))
            for r in rows
        ]

    @staticmethod
    def _public_model(row: Row) -> dict | None:
        """What a customer's app needs to use a custom 3D model. Internals (problems, warnings, admin notes) stay internal."""
        if row.get("provider") != "custom_3d" or not row.get("model_meta"):
            return None
        meta = row["model_meta"]
        stats = meta.get("stats") or {}
        return {
            "schema": meta.get("schema"),
            "kind": meta.get("kind"),
            "sha256": row.get("model_sha256"),
            "bytes": row.get("model_bytes"),
            "triangles": stats.get("triangles"),
            "fit": meta.get("fit"),
        }

    @staticmethod
    def _safe_placement(row: Row) -> Row:
        """A broken placement record is dropped, not sent: the app then uses its built-in layout."""
        if row.get("placement") is not None:
            problems = validate_placement(row["placement"])
            if problems:
                logger.warning("Filter %s has an invalid placement and is served without it: %s", row["id"], problems[0])
                return {**row, "placement": None}
        return row

    def list_filters(
        self, page: PageParams, *, category_id: UUID | None, q: str | None, provider: str | None = None
    ) -> Page[FilterSummary]:
        rows, total = self.filters.list_active(
            category_id=category_id, q=q, limit=page.page_size, offset=page.offset, provider=provider
        )
        return Page(items=self._summaries(rows), total=total, page=page.page, page_size=page.page_size)

    def featured(self, limit: int = 20) -> list[FilterSummary]:
        return self._summaries(self.filters.list_featured_active(limit))

    def _active_filter(self, filter_id: UUID) -> Row:
        row = self.filters.get_active(filter_id)
        if row is None:
            raise NotFoundError("Filter not found.", code="filter_not_found")
        return row

    def get_filter(self, filter_id: UUID) -> FilterSummary:
        return self._summaries([self._active_filter(filter_id)])[0]

    def preview(self, filter_id: UUID) -> FilterPreview:
        row = self._active_filter(filter_id)
        ttl = self.settings.signed_url_ttl_seconds
        bucket = self.settings.supabase_bucket_filter_previews

        def sign(path: str | None) -> str | None:
            return self.storage.sign_download(bucket, path, ttl) if path else None

        return FilterPreview(
            filter_id=row["id"],
            name=row["name"],
            thumbnail_url=sign(row["thumbnail_path"]),
            preview_url=sign(row["preview_path"]),
            expires_in=ttl,
        )

    def asset_access(self, filter_id: UUID) -> FilterAssetAccess:
        row = self._active_filter(filter_id)
        if not row["asset_path"]:
            raise NotFoundError("This filter has no asset yet.", code="asset_not_available")
        ttl = self.settings.signed_url_ttl_seconds
        url = self.storage.sign_download(self.settings.supabase_bucket_filter_assets, row["asset_path"], ttl)
        return FilterAssetAccess(filter_id=row["id"], url=url, expires_in=ttl, version=row["updated_at"])

    # ---- categories ----
    def list_categories(self, page: PageParams) -> Page[CategoryOut]:
        rows, total = self.categories.list_active(page.page_size, page.offset)
        return Page(items=[CategoryOut(**r) for r in rows], total=total, page=page.page, page_size=page.page_size)

    def get_category(self, category_id: UUID) -> CategoryOut:
        row = self.categories.get_active(category_id)
        if row is None:
            raise NotFoundError("Category not found.", code="category_not_found")
        return CategoryOut(**row)

    def category_filters(self, category_id: UUID, page: PageParams) -> Page[FilterSummary]:
        self.get_category(category_id)
        return self.list_filters(page, category_id=category_id, q=None)
