"""Looks that ship inside the Flutter app (not in the database), shown next to the database catalogue."""

from typing import Literal

from pydantic import BaseModel, Field


class BundledLook(BaseModel):
    slug: str
    name: str
    kind: Literal["hair", "beard"]
    style: Literal["beard", "moustache"] | None = Field(None, description="Beards only")
    has_2d: bool = Field(description="Ships as a 2D picture (overlay engine)")
    has_3d: bool = Field(description="Ships as a 3D model (custom AR engine)")


class BundledFilters(BaseModel):
    app_version: str = Field(description="pubspec version of the app these looks were read from")
    total: int = Field(description="Distinct looks built into the app")
    hair: int
    beard: int
    moustache: int = Field(description="Of the beard looks, how many are moustaches")
    images_2d: int
    models_3d: int
    items: list[BundledLook]
