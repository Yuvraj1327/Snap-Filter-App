"""Admin schemas for the Hairstyles and Beards & Moustaches management sections.

Both sections are views over the one `filters` table (`kind = 'hair'` / `kind = 'beard'`): nothing is copied, so a record can
never exist twice. Every number is counted from the database.
"""

from typing import Literal

from pydantic import BaseModel, ConfigDict, Field

from app.schemas.catalog import AdminFilterOut
from app.schemas.common import ShortName

StyleKind = Literal["hair", "beard"]
BeardStyle = Literal["beard", "moustache"]
StyleStatus = Literal["published", "draft"]


class StyleCounts(BaseModel):
    total: int
    published: int = Field(description="Active (is_active = true): shown to customers when its category is active too")
    draft: int = Field(description="Inactive (is_active = false): never shown to customers")


class BeardStyleCounts(StyleCounts):
    style: BeardStyle


class StyleTypeCounts(BaseModel):
    models_3d: int = Field(description="GLB models rendered on the phone (custom_3d)")
    images_2d: int = Field(description="Flat 2D pictures (overlay_2d)")
    lenses: int = Field(description="Snap / Camera Kit Lenses (snap_lens, model_3d)")


class AppFilterCounts(BaseModel):
    """Every filter in the app, whatever its type, counted from `public.filters`."""

    total: int
    hair: int = Field(description="Filters whose type is hair")
    beard: int = Field(description="Filters whose type is beard (beards and moustaches)")
    unclassified: int = Field(description="Filters with no hair/beard type yet (added by hand)")
    published: int
    draft: int
    models_3d: int
    images_2d: int
    lenses: int


class StyleSummary(BaseModel):
    kind: StyleKind
    total: int
    published: int
    draft: int
    published_hidden: int = Field(description="Published, but its category is disabled, so customers cannot see it")
    types: StyleTypeCounts
    needs_attention: int = Field(description="3D models whose automatic analysis is not 'ok' (cannot be published)")
    without_human_photo: int = Field(description="3D models still using the automatic drawing instead of a realistic portrait")
    unclassified_filters: int = Field(
        description="Filters that have no hair/beard type at all (created by hand); they appear in Filter Management only"
    )
    app_filters: AppFilterCounts = Field(description="All filters in the app, so the section totals can be compared with the whole catalogue")
    by_style: list[BeardStyleCounts] | None = Field(None, description="Beards only: separate beard and moustache counts")


class AdminStyleOut(AdminFilterOut):
    beard_style: BeardStyle | None = Field(None, description="The admin's choice (beards only); null = not chosen")
    style: BeardStyle | None = Field(None, description="Effective style of a beard-kind filter; null for hairstyles")
    category_active: bool
    live: bool = Field(description="Published AND its category is active: customers can see it right now")
    has_human_photo: bool = Field(description="The thumbnail is an uploaded realistic portrait (3D) / a picture (2D)")


class StyleUpdate(BaseModel):
    """Send only the fields to change. Availability is changed through publish / unpublish."""

    model_config = ConfigDict(extra="forbid")

    name: ShortName | None = None
    description: str | None = Field(None, max_length=1000)
    sort_order: int | None = None
    style: BeardStyle | None = Field(None, description="Beards & Moustaches only")


class ClassifyRequest(BaseModel):
    """Give a filter that has no type yet its type (the section it is sent to decides hair or beard)."""

    model_config = ConfigDict(extra="forbid")

    style: BeardStyle | None = Field(None, description="Beards & Moustaches only; default beard")
