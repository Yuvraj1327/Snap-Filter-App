"""Hairstyles and Beards & Moustaches management.

A thin, kind-scoped layer over the existing catalogue service: uploading, previewing, publishing and deleting reuse
`AdminCatalogService` unchanged, so the 2D / 3D upload workflows keep working exactly as before. This layer adds
  * counts and lists restricted to one kind, taken straight from `public.filters`;
  * duplicate prevention (the same name within a kind, or the very same GLB file);
  * the beard / moustache label;
  * a typed-name confirmation before anything is deleted.
Every method is reached only through the admin router (`require_admin`).
"""

import hashlib
from uuid import UUID

from psycopg import Connection

from app.config import Settings
from app.core.exceptions import ConflictError, NotFoundError, UnprocessableError
from app.integrations.storage import StorageClient
from app.repositories.base import Row
from app.repositories.styles import StyleRepository
from app.schemas.admin_styles import (
    AdminStyleOut,
    AppFilterCounts,
    BeardStyleCounts,
    StyleSummary,
    StyleTypeCounts,
    StyleUpdate,
)
from app.schemas.catalog import FilterUpdate
from app.schemas.common import Page
from app.services.admin_catalog import HUMAN_PREVIEW, AdminCatalogService
from app.utils.pagination import PageParams

LABEL = {"hair": "hairstyle", "beard": "beard or moustache"}


class AdminStyleService:
    def __init__(self, conn: Connection[Row], storage: StorageClient, settings: Settings) -> None:
        self.conn = conn
        self.catalog = AdminCatalogService(conn, storage, settings)
        self.styles = StyleRepository(conn)

    # ------------------------------------------------------------ reading
    def summary(self, kind: str) -> StyleSummary:
        row = self.styles.summary(kind)
        by_style = None
        if kind == "beard":
            counts = {r["style"]: r for r in self.styles.style_counts()}
            by_style = [
                BeardStyleCounts(
                    style=s,
                    total=counts.get(s, {}).get("total", 0),
                    published=counts.get(s, {}).get("published", 0),
                    draft=counts.get(s, {}).get("draft", 0),
                )
                for s in ("beard", "moustache")
            ]
        return StyleSummary(
            kind=kind,
            total=row["total"],
            published=row["published"],
            draft=row["draft"],
            published_hidden=row["published_hidden"],
            types=StyleTypeCounts(models_3d=row["models_3d"], images_2d=row["images_2d"], lenses=row["lenses"]),
            needs_attention=row["needs_attention"],
            without_human_photo=row["without_human_photo"],
            unclassified_filters=self.styles.unclassified(),
            app_filters=AppFilterCounts(**self.styles.app_totals()),
            by_style=by_style,
        )

    def _out(self, rows: list[Row]) -> list[AdminStyleOut]:
        base = self.catalog._to_out(rows)  # signs the thumbnail / preview URLs and derives placement_status
        out = []
        for item, row in zip(base, rows, strict=True):
            human = (row.get("model_meta") or {}).get("thumbnail") == HUMAN_PREVIEW if row["provider"] == "custom_3d" else bool(
                row["thumbnail_path"]
            )
            out.append(
                AdminStyleOut(
                    **item.model_dump(),
                    beard_style=row["beard_style"],
                    style=row["style"],
                    category_active=row["category_active"],
                    live=bool(row["is_active"] and row["category_active"]),
                    has_human_photo=human,
                )
            )
        return out

    def list_items(
        self,
        kind: str,
        page: PageParams,
        *,
        style: str | None = None,
        status: str | None = None,
        provider: str | None = None,
        q: str | None = None,
    ) -> Page[AdminStyleOut]:
        published = {"published": True, "draft": False}.get(status or "")
        rows, total = self.styles.list_items(
            kind, style=style, published=published, provider=provider, q=q, limit=page.page_size, offset=page.offset
        )
        return Page(items=self._out(rows), total=total, page=page.page, page_size=page.page_size)

    def _row(self, kind: str, filter_id: UUID) -> Row:
        """The item, but only when it belongs to this section: a beard id sent to the hairstyle API is simply not found."""
        row = self.styles.get(filter_id)
        if row is None or row["kind"] != kind:
            raise NotFoundError(f"This {LABEL[kind]} does not exist.", code="style_not_found")
        return row

    def get(self, kind: str, filter_id: UUID) -> AdminStyleOut:
        return self._out([self._row(kind, filter_id)])[0]

    def list_unclassified(
        self, page: PageParams, *, status: str | None = None, provider: str | None = None, q: str | None = None
    ) -> Page[AdminStyleOut]:
        """Filters that have no hair/beard type (added by hand). They are real filters of the app, listed so they can be sorted."""
        published = {"published": True, "draft": False}.get(status or "")
        rows, total = self.styles.list_unclassified(
            published=published, provider=provider, q=q, limit=page.page_size, offset=page.offset
        )
        return Page(items=self._out(rows), total=total, page=page.page, page_size=page.page_size)

    def classify(self, kind: str, filter_id: UUID, style: str | None) -> AdminStyleOut:
        """Moves a type-less filter into this section. Only sets its type: the files, publish state and category are untouched."""
        if style is not None and kind != "beard":
            raise UnprocessableError("Only beards and moustaches have a style.", code="invalid_style")
        with self.conn.transaction():
            self.styles.lock(kind)
            row = self.styles.get(filter_id)
            if row is None:
                raise NotFoundError("This filter does not exist.", code="filter_not_found")
            if row["kind"] is not None:
                raise ConflictError(
                    "This filter already has a type. Edit it in its own section.", code="already_classified"
                )
            self._reject_duplicate_name(kind, row["name"])
            self.styles.classify(filter_id, kind, (style or "beard") if kind == "beard" else None)
        return self.get(kind, filter_id)

    # ------------------------------------------------------------ duplicates
    def _reject_duplicate_name(self, kind: str, name: str, exclude_id: UUID | None = None) -> None:
        other = self.styles.find_by_name(kind, name, exclude_id)
        if other:
            raise ConflictError(
                f"A {LABEL[kind]} named '{other['name']}' already exists. Edit it instead of adding it again.",
                code="duplicate_style",
                details={"existing_id": str(other["id"])},
            )

    def _reject_duplicate_model(self, data: bytes) -> None:
        other = self.styles.find_by_model_hash(hashlib.sha256(data).hexdigest())
        if other:
            raise ConflictError(
                f"This exact 3D model was already uploaded as '{other['name']}'. Edit that item instead of adding it again.",
                code="duplicate_model",
                details={"existing_id": str(other["id"])},
            )

    # ------------------------------------------------------------ create
    def upload_model(
        self, kind: str, data: bytes, *, filename: str, name: str | None, style: str | None = None
    ) -> AdminStyleOut:
        """GLB in, finished DRAFT out (the existing automatic 3D workflow). Refuses a name or a file that already exists."""
        if style is not None and kind != "beard":
            raise UnprocessableError("Only beards and moustaches have a style.", code="invalid_style")
        wanted = (name or "").strip() or self.catalog._suggest_name(filename)
        with self.conn.transaction():
            self.styles.lock(kind)
            self._reject_duplicate_name(kind, wanted)
            self._reject_duplicate_model(data)
            created = self.catalog.auto_create_3d_filter(data, filename=filename, kind=kind, name=wanted)
            if kind == "beard":
                self.styles.set_beard_style(created.id, style or "beard")
        return self.get(kind, created.id)

    # ------------------------------------------------------------ edit
    def update(self, kind: str, filter_id: UUID, body: StyleUpdate) -> AdminStyleOut:
        self._row(kind, filter_id)
        values = body.model_dump(exclude_unset=True)
        style = values.pop("style", None)
        if style is not None and kind != "beard":
            raise UnprocessableError("Only beards and moustaches have a style.", code="invalid_style")
        for required in ("name", "sort_order"):
            if required in values and values[required] is None:
                values.pop(required)
        with self.conn.transaction():
            if "name" in values:
                self.styles.lock(kind)
                self._reject_duplicate_name(kind, values["name"], exclude_id=filter_id)
            if values:
                self.catalog.update_filter(filter_id, FilterUpdate(**values))
            if style is not None:
                self.styles.set_beard_style(filter_id, style)
        return self.get(kind, filter_id)

    # ------------------------------------------------------------ publish / delete
    def set_published(self, kind: str, filter_id: UUID, published: bool) -> AdminStyleOut:
        self._row(kind, filter_id)
        self.catalog.set_filter_active(filter_id, published)  # keeps every existing publish rule (analysis ok, files, placement)
        return self.get(kind, filter_id)

    def delete(self, kind: str, filter_id: UUID, confirm_name: str) -> None:
        row = self._row(kind, filter_id)
        if confirm_name.strip() != row["name"].strip():
            raise UnprocessableError(
                "To delete this item, confirm its exact name.",
                code="confirmation_mismatch",
            )
        self.catalog.delete_filter(filter_id)  # also removes the stored files
