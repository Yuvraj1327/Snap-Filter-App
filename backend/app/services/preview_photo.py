"""The human preview picture of a filter: a realistic portrait shown in the camera carousel, in Explore and on Home.

It is a thumbnail only, stored beside the filter (never inside the 3D model), so it can be replaced without touching the GLB. The
admin uploads a PNG / JPEG / WebP; this module validates it, crops it to a square around the centre (portraits are framed with the
face in the middle) and encodes two WebP sizes: a grid thumbnail and a larger preview.
"""
from __future__ import annotations

import io
from dataclasses import dataclass

from PIL import Image, ImageOps, UnidentifiedImageError

from app.services.filter_imaging import ImageRejected

MAX_PHOTO_BYTES = 12 * 1024 * 1024
MAX_PIXELS = 40_000_000
MIN_SIDE = 256
THUMB_SIDE = 384
PREVIEW_SIDE = 768
_ALLOWED = ("PNG", "JPEG", "WEBP")


@dataclass(frozen=True)
class PreviewPhoto:
    thumbnail_webp: bytes  # THUMB_SIDE square: list cards, carousel, Home
    preview_webp: bytes  # up to PREVIEW_SIDE square
    source_side: int


def _encode(im: Image.Image, side: int, quality: int) -> bytes:
    out = im if im.width <= side else im.resize((side, side), Image.Resampling.LANCZOS)
    buf = io.BytesIO()
    out.save(buf, "WEBP", quality=quality, method=6)
    return buf.getvalue()


def process_preview_photo(data: bytes) -> PreviewPhoto:
    if not data:
        raise ImageRejected("empty_file", "The file is empty.")
    if len(data) > MAX_PHOTO_BYTES:
        raise ImageRejected("file_too_large", f"The picture is larger than {MAX_PHOTO_BYTES // (1024 * 1024)} MB.")
    try:
        im = Image.open(io.BytesIO(data))
        fmt = im.format
        width, height = im.size
    except (UnidentifiedImageError, OSError, ValueError):
        raise ImageRejected("not_an_image", "This file is not a PNG, JPEG or WebP picture.") from None
    if fmt not in _ALLOWED:
        raise ImageRejected("unsupported_format", "Upload a PNG, JPEG or WebP picture.")
    if getattr(im, "n_frames", 1) > 1:
        raise ImageRejected("animated_image", "Animated pictures are not supported. Upload a single still image.")
    if width * height > MAX_PIXELS:
        raise ImageRejected("image_too_large", "The picture has too many pixels. Resize it to at most about 6000 x 6000.")
    if min(width, height) < MIN_SIDE:
        raise ImageRejected("image_too_small", f"The picture is too small: at least {MIN_SIDE} px on each side.")
    try:
        im = ImageOps.exif_transpose(im).convert("RGB")
    except (OSError, ValueError):
        raise ImageRejected("not_an_image", "The picture is damaged and cannot be read.") from None
    side = min(im.size)
    left, top = (im.width - side) // 2, (im.height - side) // 2
    square = im.crop((left, top, left + side, top + side))
    return PreviewPhoto(_encode(square, THUMB_SIDE, 80), _encode(square, PREVIEW_SIDE, 82), side)
