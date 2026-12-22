"""Admin management of categories, filters and filter assets.

Every method here is reached only through the admin router (`require_admin`).
"""

import logging
import re
import uuid
from pathlib import Path
from uuid import UUID

from psycopg import Connection
from psycopg.types.json import Jsonb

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
    check_lens_fields,
)
from app.schemas.common import Page
from app.services.filter_imaging import (
    ImageRejected,
    ProcessedFilter,
    load_asset_webp,
    process_filter_image,
    render_previews,
)
from app.services.filter_placement import validate_placement
from app.services.media import sign_many
from app.services.model_3d import GlbError, ModelAnalysis, analyze_glb
from app.services.model_3d_preview import render_previews as render_model_previews
from app.services.preview_photo import process_preview_photo
from app.utils.pagination import PageParams

logger = logging.getLogger(__name__)

# File part of a storage path: starts alphanumeric, no slashes or spaces.
_FILE_RE = re.compile(r"^[A-Za-z0-9][A-Za-z0-9._-]{0,200}$")
HUMAN_PREVIEW = "human_preview"  # model_meta.thumbnail: the thumbnail is an uploaded portrait, not the automatic drawing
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
            (p for r in rows for p in (r["thumbnail_path"], r["preview_path"])),
            self.settings.signed_url_ttl_seconds,
        )
        return [
            AdminFilterOut(
                **r,
                thumbnail_url=urls.get(r["thumbnail_path"]),
                preview_url=urls.get(r["preview_path"]),
                placement_status=self._placement_status(r),
            )
            for r in rows
        ]

    @staticmethod
    def _placement_status(row: Row) -> str:
        """none: a hand-made filter (the app uses its built-in layout) / ok / needs_review: the detected
        type is uncertain and not yet confirmed / invalid: the metadata is missing or unusable."""
        meta = row.get("asset_meta") or {}
        if row.get("placement") is None:
            return "invalid" if meta.get("auto") else "none"
        if validate_placement(row["placement"]):
            return "invalid"
        return "needs_review" if meta.get("needs_review") else "ok"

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
        new_id = self.filters.create(
            body.category_id,
            body.name,
            body.description,
            body.sort_order,
            body.provider,
            body.lens_id,
            body.lens_group_id,
        )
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
        new_kind = values.pop("kind", None)
        if values.get("provider") is None:
            values.pop("provider", None)
        self._check_provider_change(current, values)

        if "category_id" in values:
            self._require_category(values["category_id"])
        fresh: list[tuple[str, str]] = []
        if new_kind and new_kind != current["kind"]:
            values.update(self._switch_kind(current, new_kind, explicit_category="category_id" in values, fresh=fresh))
        elif new_kind and (current["asset_meta"] or {}).get("needs_review"):
            values.update(self._confirm_kind(current))  # same type sent again = "yes, this is right"
        try:
            return self._apply_update(filter_id, current, values)
        except Exception:
            for bucket, path in fresh:  # files made for this edit: nothing references them now
                self._remove_quietly(bucket, [path])
            raise

    @staticmethod
    def _check_provider_change(current: Row, values: dict) -> None:
        """Provider / Lens fields only make sense together; a live filter must stay usable."""
        if not any(k in values for k in ("provider", "lens_id", "lens_group_id")):
            return
        merged = {k: values.get(k, current[k]) for k in ("provider", "lens_id", "lens_group_id")}
        try:
            check_lens_fields(merged["provider"], merged["lens_id"], merged["lens_group_id"])
        except ValueError as exc:
            raise UnprocessableError(str(exc), code="invalid_lens") from None
        if current["is_active"] and merged["provider"] in ("snap_lens", "model_3d") and not merged["lens_id"]:
            raise UnprocessableError("Disable the filter before removing its Lens.", code="filter_not_ready")
        if current["is_active"] and merged["provider"] in ("overlay_2d", "custom_3d") and not (
            current["asset_path"] and current["thumbnail_path"]
        ):
            raise UnprocessableError("Disable the filter before switching it to a 2D filter without a picture.", code="filter_not_ready")

    def _apply_update(self, filter_id: UUID, current: Row, values: dict) -> AdminFilterOut:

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

    # ======================= automatic upload =======================
    def _category_for_kind(self, kind: str) -> UUID:
        """The catalogue category a detected kind belongs to; created when none exists yet."""
        word, label, order = ("hair", "Hairstyles", 0) if kind == "hair" else ("beard", "Beards", 1)
        found = self.categories.find_by_name_word(word)
        if found is not None:
            return found
        return self.categories.create(label, None, order)

    def _switch_kind(
        self, current: Row, kind: str, *, explicit_category: bool, fresh: list[tuple[str, str]]
    ) -> dict:
        """The admin says the detected type is wrong: use the placement computed for the other type, and
        redraw the thumbnail and preview so they show the corrected alignment."""
        values: dict = {"kind": kind}
        meta = dict(current["asset_meta"] or {})
        alternative = meta.get("alternative_placement")
        if alternative and alternative.get("kind") == kind:
            meta["alternative_placement"] = current["placement"]
            meta["needs_review"] = False
            meta["kind_confidence"] = 1.0
            meta["kind_overridden"] = True
            meta["warnings"] = [w for w in meta.get("warnings", []) if not w.startswith("Not sure")]
            values["placement"] = Jsonb(alternative)
            values["asset_meta"] = Jsonb(meta)
            if current["asset_path"] and current["thumbnail_path"] and current["preview_path"]:
                values.update(self._redraw_previews(current, alternative, fresh))
        if not explicit_category and current["kind"] is not None:
            values["category_id"] = self._category_for_kind(kind)
        return values

    @staticmethod
    def _confirm_kind(current: Row) -> dict:
        """The admin looked at an uncertain detection and agrees with it."""
        meta = dict(current["asset_meta"] or {})
        meta.update(needs_review=False, kind_confidence=1.0, kind_overridden=True)
        meta["warnings"] = [w for w in meta.get("warnings", []) if not w.startswith("Not sure")]
        values: dict = {"asset_meta": Jsonb(meta)}
        if isinstance(current["placement"], dict):
            values["placement"] = Jsonb({**current["placement"], "kind_confidence": 1.0})
        return values

    def _redraw_previews(self, current: Row, placement: dict, fresh: list[tuple[str, str]]) -> dict:
        try:
            blob = self.storage.download(self.settings.supabase_bucket_filter_assets, current["asset_path"])
            thumb, preview = render_previews(load_asset_webp(blob), placement)
        except ImageRejected as exc:
            raise UnprocessableError(exc.message, code=exc.code) from None
        bucket = self.settings.supabase_bucket_filter_previews
        token = uuid.uuid4().hex[:8]
        out: dict[str, str] = {}
        for field, blob_out in (("thumbnail_path", thumb), ("preview_path", preview)):
            path = f"{current['id']}/{field.split('_')[0]}-{token}.webp"
            self.storage.upload(bucket, path, blob_out, "image/webp")
            fresh.append((bucket, path))
            out[field] = path
        return out

    @staticmethod
    def _suggest_name(filename: str) -> str:
        stem = re.sub(r"\.[A-Za-z0-9]{1,5}$", "", Path(filename).name)
        words = re.sub(r"[^A-Za-z0-9]+", " ", stem).strip()
        # "classic_short-3f9a" -> "Classic Short"; a trailing hash-like token is dropped.
        parts = [w for w in words.split() if not re.fullmatch(r"[0-9a-f]{6,}", w, re.I)]
        name = " ".join(parts).title()[:100].strip()
        return name or "New filter"

    def auto_create_filter(
        self, data: bytes, *, filename: str, name: str | None = None, kind: str | None = None
    ) -> AdminFilterOut:
        """Upload-only workflow: picture in, finished (inactive) filter out.

        The picture is analysed, optimised and stored together with a thumbnail, a preview and the
        automatically generated placement metadata. The filter stays inactive until the admin publishes it
        (the existing enable endpoint), so nothing reaches customers unreviewed.
        """
        try:
            result = process_filter_image(data, name_hint=name or Path(filename).stem, kind=kind)  # type: ignore[arg-type]
        except ImageRejected as exc:
            raise UnprocessableError(exc.message, code=exc.code) from None

        display_name = (name or "").strip() or self._suggest_name(filename)
        new_id = self.filters.create(self._category_for_kind(result.kind), display_name, None, 0)
        uploaded: list[tuple[str, str]] = []
        try:
            # The untouched upload goes first and is never replaced: reprocessing reads it, nothing writes it.
            original_path = f"{new_id}/original-{uuid.uuid4().hex[:8]}.{result.source_format}"
            original_bucket = self.settings.supabase_bucket_filter_originals
            self.storage.upload(original_bucket, original_path, data, f"image/{result.source_format}")
            uploaded.append((original_bucket, original_path))
            paths = self._store_processed(new_id, result, uploaded)
            self.filters.update(
                new_id,
                {
                    **paths,
                    "original_path": original_path,
                    "kind": result.kind,
                    "placement": Jsonb(result.placement),
                    "asset_meta": Jsonb(self._asset_meta(result, kind_overridden=kind is not None)),
                },
            )
        except Exception:
            # Leave nothing half-made behind: no row without files, no files without a row.
            self.filters.delete(new_id)
            for bucket, path in uploaded:
                self._remove_quietly(bucket, [path])
            raise
        return self.get_filter(new_id)

    # ======================= custom 3D models =======================
    def auto_create_3d_filter(self, data: bytes, *, filename: str, kind: str, name: str | None = None) -> AdminFilterOut:
        """GLB in, finished (inactive) 3D filter out. Nothing about alignment is typed in: the backend validates the file, measures it
        against the fitting template, derives the fit profile and draws a thumbnail and preview. The stored GLB is the upload, byte for
        byte (it is never re-encoded, so the original is preserved). It stays inactive until the admin publishes it, and it can only be
        published when the analysis says `ok`."""
        analysis = analyze_glb(data, force_kind=kind)
        self._require_usable_model(analysis, kind)
        try:
            thumb, preview = render_model_previews(data, analysis.kind)
        except GlbError as exc:
            raise UnprocessableError(str(exc), code="model_invalid") from None

        display_name = (name or "").strip() or self._suggest_name(filename)
        new_id = self.filters.create(self._category_for_kind(kind), display_name, None, 0, provider="custom_3d")
        uploaded: list[tuple[str, str]] = []
        try:
            paths = self._store_model(new_id, data, thumb, preview, analysis, uploaded)
            self.filters.update(new_id, {**paths, **self._model_columns(analysis, data), "kind": kind})
        except Exception:
            self.filters.delete(new_id)
            for bucket, path in uploaded:
                self._remove_quietly(bucket, [path])
            raise
        return self.get_filter(new_id)

    @staticmethod
    def _require_usable_model(analysis: ModelAnalysis, kind: str) -> None:
        if analysis.problems:
            raise UnprocessableError(" ".join(analysis.problems), code="model_invalid")
        detected = analysis.stats.get("detectedKind")
        if detected and detected != kind:
            raise UnprocessableError(
                f"This model looks like a {'hairstyle' if detected == 'hair' else 'beard'}, but you filed it under "
                f"{'Hairstyles' if kind == 'hair' else 'Beards'}. Pick the matching type.",
                code="kind_mismatch",
            )

    def _store_model(
        self, filter_id: UUID, data: bytes, thumb: bytes, preview: bytes, analysis: ModelAnalysis, uploaded: list[tuple[str, str]]
    ) -> dict:
        token = uuid.uuid4().hex[:8]
        plan = (
            ("asset_path", self.settings.supabase_bucket_filter_assets, f"{filter_id}/model-{token}.glb", data, "model/gltf-binary"),
            ("thumbnail_path", self.settings.supabase_bucket_filter_previews, f"{filter_id}/thumbnail-{token}.webp", thumb, "image/webp"),
            ("preview_path", self.settings.supabase_bucket_filter_previews, f"{filter_id}/preview-{token}.webp", preview, "image/webp"),
        )
        paths: dict[str, str] = {}
        for field, bucket, path, blob, mime in plan:
            self.storage.upload(bucket, path, blob, mime)
            uploaded.append((bucket, path))
            paths[field] = path
        return paths

    @staticmethod
    def _model_columns(analysis: ModelAnalysis, data: bytes, *, thumbnail: str = "automatic_schematic") -> dict:
        return {
            "model_meta": Jsonb({**analysis.to_meta(), "thumbnail": thumbnail}),
            "model_sha256": analysis.stats["sha256"],
            "model_bytes": len(data),
        }

    @staticmethod
    def _require_publishable_model(row: Row) -> None:
        meta = row.get("model_meta") or {}
        if not (row["asset_path"] and row["thumbnail_path"] and row.get("model_sha256")):
            raise UnprocessableError("A 3D filter needs its model and thumbnail before it can be enabled.", code="filter_not_ready")
        if meta.get("status") != "ok":
            why = (meta.get("problems") or meta.get("warnings") or ["The model analysis did not pass."])[0]
            raise UnprocessableError(f"This model cannot be published yet: {why}", code="model_not_ready")

    def _reprocess_model(self, row: Row) -> AdminFilterOut:
        """Re-measure the stored GLB (after the analyzer improved) and redraw its previews. The GLB itself is only read."""
        try:
            data = self.storage.download(self.settings.supabase_bucket_filter_assets, row["asset_path"])
        except (KeyError, FileNotFoundError):
            raise UnprocessableError("The stored model could not be found.", code="no_original") from None
        analysis = analyze_glb(data, force_kind=row["kind"])
        self._require_usable_model(analysis, row["kind"])
        if row["is_active"] and analysis.status != "ok":
            raise UnprocessableError("Disable the filter first: the re-measured model no longer passes.", code="model_not_ready")
        if (row.get("model_meta") or {}).get("thumbnail") == HUMAN_PREVIEW:
            # The admin's realistic portrait is not redrawn: only the measurement of the model is refreshed.
            self.filters.update(row["id"], self._model_columns(analysis, data, thumbnail=HUMAN_PREVIEW))
            return self.get_filter(row["id"])
        try:
            thumb, preview = render_model_previews(data, analysis.kind)
        except GlbError as exc:
            raise UnprocessableError(str(exc), code="model_invalid") from None
        bucket = self.settings.supabase_bucket_filter_previews
        token = uuid.uuid4().hex[:8]
        fresh: dict[str, str] = {}
        uploaded: list[tuple[str, str]] = []
        try:
            for field, blob in (("thumbnail_path", thumb), ("preview_path", preview)):
                path = f"{row['id']}/{field.split('_')[0]}-{token}.webp"
                self.storage.upload(bucket, path, blob, "image/webp")
                uploaded.append((bucket, path))
                fresh[field] = path
            self.filters.update(row["id"], {**fresh, **self._model_columns(analysis, data)})
        except Exception:
            for b, p in uploaded:
                self._remove_quietly(b, [p])
            raise
        for field in ("thumbnail_path", "preview_path"):
            if row[field] and row[field] != fresh[field]:
                self._remove_quietly(bucket, [row[field]])
        return self.get_filter(row["id"])

    def set_preview_image(self, filter_id: UUID, data: bytes) -> AdminFilterOut:
        """Replace the thumbnail and preview of a filter with a realistic human portrait (any provider). The filter's model / asset is
        never read or written: the picture is a thumbnail only, so the live effect is always the real 3D model (or 2D picture).
        Both WebP files get fresh names; the old ones are removed only after the row points at the new ones. A filter that is live
        stays live (it always has a thumbnail)."""
        row = self._row(filter_id)
        try:
            photo = process_preview_photo(data)
        except ImageRejected as exc:
            raise UnprocessableError(exc.message, code=exc.code) from None
        bucket = self.settings.supabase_bucket_filter_previews
        token = uuid.uuid4().hex[:8]
        fresh: dict[str, str] = {}
        uploaded: list[tuple[str, str]] = []
        try:
            for field, blob in (("thumbnail_path", photo.thumbnail_webp), ("preview_path", photo.preview_webp)):
                path = f"{filter_id}/{field.split('_')[0]}-{token}.webp"
                self.storage.upload(bucket, path, blob, "image/webp")
                uploaded.append((bucket, path))
                fresh[field] = path
            values: dict = dict(fresh)
            if row["provider"] == "custom_3d":
                values["model_meta"] = Jsonb({**(row.get("model_meta") or {}), "thumbnail": HUMAN_PREVIEW})
            self.filters.update(filter_id, values)
        except Exception:
            for b, p in uploaded:
                self._remove_quietly(b, [p])
            raise
        for field in ("thumbnail_path", "preview_path"):
            if row[field] and row[field] != fresh[field]:
                self._remove_quietly(bucket, [row[field]])
        return self.get_filter(filter_id)

    def reprocess_filter(self, filter_id: UUID, kind: str | None = None) -> AdminFilterOut:
        """Rebuild the optimised asset, thumbnail, preview and placement from the stored ORIGINAL (after an
        analyzer improvement, or to fix a wrong type).

        The original is only ever read. The new files get fresh names, so the old ones stay valid until the
        database row points at the new ones; only then are the old optimised files removed. Name, category and
        availability are kept.
        """
        row = self._row(filter_id)
        if row["provider"] == "custom_3d":
            return self._reprocess_model(row)
        original_path = row["original_path"]
        if not original_path:
            raise UnprocessableError(
                "This filter has no stored original (it was not uploaded through the automatic upload).",
                code="no_original",
            )
        meta = dict(row["asset_meta"] or {})
        try:
            data = self.storage.download(self.settings.supabase_bucket_filter_originals, original_path)
        except (KeyError, FileNotFoundError):
            raise UnprocessableError("The stored original could not be found.", code="no_original") from None
        # A type somebody already confirmed (or that is live in the app) is not re-guessed.
        keep = row["kind"] if row["kind"] and (row["is_active"] or meta.get("kind_overridden")) else None
        forced = kind or keep
        try:
            result = process_filter_image(data, name_hint=row["name"], kind=forced)  # type: ignore[arg-type]
        except ImageRejected as exc:
            raise UnprocessableError(exc.message, code=exc.code) from None

        new_meta = self._asset_meta(result, kind_overridden=bool(kind) or bool(meta.get("kind_overridden")))
        new_meta["reprocessed"] = int(meta.get("reprocessed", 0)) + 1
        uploaded: list[tuple[str, str]] = []
        try:
            paths = self._store_processed(filter_id, result, uploaded)
            self.filters.update(
                filter_id,
                {
                    **paths,
                    "kind": result.kind,
                    "placement": Jsonb(result.placement),
                    "asset_meta": Jsonb(new_meta),
                },
            )
        except Exception:
            for bucket, path in uploaded:
                self._remove_quietly(bucket, [path])
            raise
        for field in _PATH_FIELDS:  # the optimised files of the previous run; `original_path` is never in here
            if row[field] and row[field] != paths[field]:
                self._remove_quietly(self._bucket_for(field), [row[field]])
        return self.get_filter(filter_id)

    def _store_processed(self, filter_id: UUID, result: ProcessedFilter, uploaded: list[tuple[str, str]]) -> dict:
        token = uuid.uuid4().hex[:8]
        plan = (
            ("asset_path", self.settings.supabase_bucket_filter_assets, f"{filter_id}/asset-{token}.webp", result.asset_webp),
            ("thumbnail_path", self.settings.supabase_bucket_filter_previews, f"{filter_id}/thumbnail-{token}.webp", result.thumbnail_webp),
            ("preview_path", self.settings.supabase_bucket_filter_previews, f"{filter_id}/preview-{token}.webp", result.preview_webp),
        )
        paths: dict[str, str] = {}
        for field, bucket, path, blob in plan:
            self.storage.upload(bucket, path, blob, "image/webp")
            uploaded.append((bucket, path))
            paths[field] = path
        return paths

    @staticmethod
    def _asset_meta(result: ProcessedFilter, *, kind_overridden: bool = False) -> dict:
        return {
            "auto": True,
            "kind_overridden": kind_overridden,
            "analyzer": result.placement["v"],
            "kind_confidence": result.kind_confidence,
            "needs_review": result.needs_review,
            "warnings": result.warnings,
            "source_size": list(result.source_size),
            "asset_size": list(result.asset_size),
            "asset_bytes": len(result.asset_webp),
            "alternative_placement": result.alternative_placement,
        }

    def set_filter_active(self, filter_id: UUID, active: bool) -> AdminFilterOut:
        row = self._row(filter_id)
        if active and row["provider"] == "custom_3d":
            self._require_publishable_model(row)
        elif active and row["provider"] != "overlay_2d":
            # A Camera Kit Lens has no picture to upload; it is usable once the Lens is known.
            if not (row["lens_id"] and row["lens_group_id"]):
                raise UnprocessableError(
                    "A Lens filter needs its Lens id and Lens Group id before it can be enabled.",
                    code="lens_not_set",
                )
        elif active and not (row["asset_path"] and row["thumbnail_path"]):
            raise UnprocessableError(
                "A filter needs an uploaded asset and thumbnail before it can be enabled.",
                code="filter_not_ready",
            )
        if active and row["provider"] != "custom_3d":
            self._require_publishable_placement(row)
        self.filters.set_active(filter_id, active)
        return self.get_filter(filter_id)

    def _require_publishable_placement(self, row: Row) -> None:
        """Automatic filters reach customers only with usable placement metadata and a confirmed type."""
        status = self._placement_status(row)
        if status == "invalid":
            raise UnprocessableError(
                "This filter's placement data is missing or invalid. Re-process it from the original or re-upload it.",
                code="placement_invalid",
            )
        if status == "needs_review":
            raise UnprocessableError(
                "The detected type (hair or beard) is uncertain. Check it and confirm the type before publishing.",
                code="kind_not_confirmed",
            )

    def delete_filter(self, filter_id: UUID) -> None:
        row = self._row(filter_id)
        self.filters.delete(filter_id)
        for field in _PATH_FIELDS:
            if row[field]:
                self._remove_quietly(self._bucket_for(field), [row[field]])
        if row["original_path"]:  # the one moment an original is deleted: the filter itself is gone
            self._remove_quietly(self.settings.supabase_bucket_filter_originals, [row["original_path"]])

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
