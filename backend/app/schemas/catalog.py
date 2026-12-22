"""Customer-facing and admin filter/category schemas."""

from datetime import datetime
from typing import Annotated, Literal
from uuid import UUID

from pydantic import BaseModel, ConfigDict, Field, StringConstraints, model_validator

from app.schemas.common import ShortName

Provider = Literal["overlay_2d", "snap_lens", "model_3d", "custom_3d"]
# Snap Lens / Lens Group ids are opaque tokens (UUID-like); no spaces or slashes.
LensRef = Annotated[str, StringConstraints(strip_whitespace=True, min_length=1, max_length=100, pattern=r"^[A-Za-z0-9._-]+$")]


def check_lens_fields(provider: str | None, lens_id: str | None, lens_group_id: str | None) -> None:
    if (lens_id is None) != (lens_group_id is None):
        raise ValueError("lens_id and lens_group_id must be given together.")
    if provider == "overlay_2d" and lens_id is not None:
        raise ValueError("A 2D filter has no Lens: leave lens_id and lens_group_id empty.")
    if provider == "custom_3d" and lens_id is not None:
        raise ValueError("A custom 3D filter runs on the device and has no Lens: leave lens_id and lens_group_id empty.")


# ---- customer ------------------------------------------------------------


class CategoryOut(BaseModel):
    id: UUID
    name: str
    description: str | None
    sort_order: int
    filter_count: int


class FilterSummary(BaseModel):
    id: UUID
    name: str
    description: str | None
    category_id: UUID
    category_name: str
    thumbnail_url: str | None = Field(None, description="Short-lived signed URL")
    sort_order: int
    updated_at: datetime
    kind: Literal["hair", "beard"] | None = Field(
        None, description="Detected type; null for filters that were never analysed"
    )
    placement: dict | None = Field(
        None,
        description="Automatically generated face-alignment metadata (schema v2). Null = the app's built-in layout.",
    )
    provider: Provider = Field(
        "overlay_2d",
        description="Which engine applies it: overlay_2d (the 2D picture engine), snap_lens or model_3d (Camera Kit Lens), "
        "custom_3d (a GLB model rendered on the device by the custom engine).",
    )
    model: dict | None = Field(
        None,
        description="custom_3d only: what the app needs to download, verify and fit the GLB "
        "(sha256, bytes, triangles, fit profile). Fetch the file from /filters/{id}/asset.",
    )
    lens_id: str | None = Field(None, description="Camera Kit Lens id (snap_lens / model_3d)")
    lens_group_id: str | None = Field(None, description="Camera Kit Lens Group id the Lens is loaded from")


class FilterPreview(BaseModel):
    filter_id: UUID
    name: str
    thumbnail_url: str | None
    preview_url: str | None
    expires_in: int


class FilterAssetAccess(BaseModel):
    filter_id: UUID
    url: str = Field(description="Short-lived signed URL for the AR asset")
    expires_in: int
    version: datetime = Field(description="Changes whenever the filter changes; use as a cache key")


# ---- admin ---------------------------------------------------------------


class AdminCategoryOut(BaseModel):
    id: UUID
    name: str
    description: str | None
    sort_order: int
    is_active: bool
    filter_count: int
    created_at: datetime
    updated_at: datetime


class CategoryCreate(BaseModel):
    model_config = ConfigDict(extra="forbid")

    name: ShortName
    description: str | None = Field(None, max_length=1000)
    sort_order: int = 0


class CategoryUpdate(BaseModel):
    model_config = ConfigDict(extra="forbid")

    name: ShortName | None = None
    description: str | None = Field(None, max_length=1000)
    sort_order: int | None = None


class AdminFilterOut(BaseModel):
    id: UUID
    category_id: UUID
    category_name: str
    name: str
    description: str | None
    asset_path: str | None
    thumbnail_path: str | None
    preview_path: str | None
    thumbnail_url: str | None
    preview_url: str | None = None
    sort_order: int
    is_active: bool
    is_featured: bool
    featured_order: int
    created_at: datetime
    updated_at: datetime
    kind: Literal["hair", "beard"] | None = None
    placement: dict | None = None
    asset_meta: dict | None = Field(
        None, description="How the picture was processed, plus warnings (automatic filters only)"
    )
    provider: Provider = "overlay_2d"
    lens_id: str | None = None
    lens_group_id: str | None = None
    original_path: str | None = Field(
        None, description="The untouched upload in the private filter-originals bucket (automatic filters only)"
    )
    model_meta: dict | None = Field(None, description="custom_3d: analysis of the stored GLB (status, problems, stats, fit)")
    model_sha256: str | None = None
    model_bytes: int | None = None
    placement_status: Literal["none", "ok", "needs_review", "invalid"] = Field(
        "none",
        description="none: hand-made filter; ok; needs_review: type not confirmed; invalid: metadata missing or unusable",
    )


class FilterCreate(BaseModel):
    """New filters are always created inactive; upload assets, set their paths,
    then enable the filter."""

    model_config = ConfigDict(extra="forbid")

    category_id: UUID
    name: ShortName
    description: str | None = Field(None, max_length=1000)
    sort_order: int = 0
    provider: Provider = "overlay_2d"
    lens_id: LensRef | None = None
    lens_group_id: LensRef | None = None

    @model_validator(mode="after")
    def _lens_fields(self) -> "FilterCreate":
        check_lens_fields(self.provider, self.lens_id, self.lens_group_id)
        return self


class FilterUpdate(BaseModel):
    """Send only the fields to change. A path set to null clears it. Availability
    is changed through the enable/disable endpoints, not here."""

    model_config = ConfigDict(extra="forbid")

    category_id: UUID | None = None
    name: ShortName | None = None
    description: str | None = Field(None, max_length=1000)
    sort_order: int | None = None
    asset_path: str | None = Field(None, max_length=300)
    thumbnail_path: str | None = Field(None, max_length=300)
    preview_path: str | None = Field(None, max_length=300)
    kind: Literal["hair", "beard"] | None = Field(
        None, description="Correct the detected type of an automatically processed filter"
    )
    provider: Provider | None = None
    lens_id: LensRef | None = None
    lens_group_id: LensRef | None = None


class UploadUrlRequest(BaseModel):
    model_config = ConfigDict(extra="forbid")

    kind: Literal["asset", "thumbnail", "preview"]
    filename: str = Field(min_length=1, max_length=120)


class UploadUrlOut(BaseModel):
    bucket: str
    path: str = Field(description="Store this in the filter's *_path field after uploading")
    upload_url: str
    token: str
