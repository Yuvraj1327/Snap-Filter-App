"""Turns an admin's uploaded filter picture into everything the catalogue stores.

One uploaded picture in, four things out (see `process_filter_image`):

* the optimised asset the app downloads (transparent WebP, cropped to its opaque bounds, at most
  `MAX_ASSET_SIDE` px on the long side),
* a grid thumbnail and a larger preview showing the filter on a neutral template face, placed with the
  very metadata that was just generated (so the admin sees the automatic alignment, not a mock-up),
* the placement metadata (`filter_placement`), and warnings for anything the admin should know.

Only PNG and WebP are accepted: they are the formats that carry an alpha channel the app can draw.
Everything is checked before it is decoded in full (size, dimensions, frame count), because the bytes
come from an upload.
"""

from __future__ import annotations

import io
from dataclasses import dataclass, field

from PIL import Image, ImageDraw, UnidentifiedImageError

from app.services.filter_placement import (
    BEARD_TOP_BELOW_NOSE,
    HAIRLINE_BELOW_BOX_TOP,
    NOSE_Y_IN_BOX,
    Kind,
    Mask,
    analyze_mask,
    guess_kind,
    validate_placement,
)

MAX_UPLOAD_BYTES = 8 * 1024 * 1024
MAX_PIXELS = 25_000_000
MIN_SIDE = 64
MAX_ASSET_SIDE = 1024
THUMB_SIDE = 256
PREVIEW_WIDTH = 640
ALPHA_FLOOR = 8  # alpha below this is invisible noise and is removed before measuring
LOW_CONFIDENCE = 0.75

# The template face the preview is drawn on, in "face units": the box is 1000 wide and 1300 tall, x
# measured from the centre, y from the top of the box. Same template the bundled filters were drawn on.
FACE_W = 1000.0
FACE_H = 1300.0


class ImageRejected(ValueError):
    """The upload cannot be used as a filter. `code` is stable for clients, the message is for people."""

    def __init__(self, code: str, message: str) -> None:
        super().__init__(message)
        self.code = code
        self.message = message


@dataclass
class ProcessedFilter:
    kind: Kind
    kind_confidence: float
    needs_review: bool
    placement: dict
    alternative_placement: dict  # what the placement would be if the admin says "it is the other kind"
    asset_webp: bytes
    thumbnail_webp: bytes
    preview_webp: bytes
    asset_size: tuple[int, int]
    source_size: tuple[int, int]
    warnings: list[str] = field(default_factory=list)
    source_format: str = "png"  # of the untouched upload (png|webp); decides the original's file extension


# ---------------------------------------------------------------- decoding / cleaning


def _open(data: bytes) -> tuple[Image.Image, str]:
    if not data:
        raise ImageRejected("empty_file", "The file is empty.")
    if len(data) > MAX_UPLOAD_BYTES:
        raise ImageRejected("file_too_large", f"The picture is larger than {MAX_UPLOAD_BYTES // (1024 * 1024)} MB.")
    try:
        im = Image.open(io.BytesIO(data))
    except (UnidentifiedImageError, OSError, ValueError):
        raise ImageRejected("not_an_image", "This file is not a PNG or WebP picture.") from None
    if im.format not in ("PNG", "WEBP"):
        raise ImageRejected("unsupported_format", "Upload a PNG or WebP picture with a transparent background.")
    if getattr(im, "n_frames", 1) > 1:
        raise ImageRejected("animated_image", "Animated pictures are not supported. Upload a single still image.")
    w, h = im.size
    if w * h > MAX_PIXELS:
        raise ImageRejected("image_too_large", "The picture has too many pixels. Export it at 4000 px or smaller.")
    if min(w, h) < MIN_SIDE:
        raise ImageRejected("image_too_small", f"The picture is too small (at least {MIN_SIDE} px on each side).")
    has_alpha = im.mode in ("RGBA", "LA", "PA") or "transparency" in im.info
    if not has_alpha:
        raise ImageRejected(
            "no_transparency",
            "This picture has no transparent background. Export the hairstyle or beard as a PNG/WebP with transparency.",
        )
    try:
        im.load()
    except (OSError, ValueError, SyntaxError):
        raise ImageRejected("corrupt_image", "The picture could not be read (the file may be damaged).") from None
    return im.convert("RGBA"), "webp" if im.format == "WEBP" else "png"


def _trim(im: Image.Image) -> Image.Image:
    """Drop invisible noise and crop to the opaque bounds (the transparent padding around the item)."""
    alpha = im.getchannel("A").point(lambda a: 0 if a < ALPHA_FLOOR else a)
    box = alpha.getbbox()
    if box is None:
        raise ImageRejected("empty_picture", "The picture is completely transparent.")
    cleaned = im.copy()
    cleaned.putalpha(alpha)
    out = cleaned.crop(box)
    total = out.width * out.height
    covered = sum(1 for a in out.getchannel("A").tobytes() if a >= 128)
    if out.width < MIN_SIDE // 2 or out.height < MIN_SIDE // 2 or covered / total < 0.04:
        raise ImageRejected("picture_too_sparse", "There is almost nothing visible in this picture.")
    return out


def _resize(im: Image.Image, size: tuple[int, int]) -> Image.Image:
    """Resize without dark/bright halos at the edges: scale in premultiplied-alpha space."""
    return im.convert("RGBa").resize(size, Image.Resampling.LANCZOS).convert("RGBA")


def _encode(im: Image.Image, quality: int) -> bytes:
    buf = io.BytesIO()
    im.save(buf, "WEBP", quality=quality, alpha_quality=95, method=6)
    return buf.getvalue()


# ---------------------------------------------------------------- template layout (mirrors the app)


def layout_on_template(placement: dict) -> tuple[float, float, float, float]:
    """Where the picture lands on the template face, as (left, top, width, height) in face units.

    The frontal-view rule the app's `placement_v2.dart` applies (yaw 0, roll 0, no jaw fitting):
    the anchor point goes to a fixed point on the face and the picture is scaled so its reference
    width spans `target` x the face width.
    """
    ax, ay = placement["anchor"]
    width = FACE_W * placement["target"] / placement["ref_w"]
    height = width * placement["aspect"]
    if placement["kind"] == "hair":
        px, py = 0.0, HAIRLINE_BELOW_BOX_TOP * FACE_H
    else:
        px, py = 0.0, (NOSE_Y_IN_BOX + BEARD_TOP_BELOW_NOSE) * FACE_H
    return px - ax * width, py - ay * height, width, height


def _draw_template_face(draw: ImageDraw.ImageDraw, to_px) -> None:
    skin, shade, dark = (226, 178, 140), (205, 156, 118), (70, 50, 40)

    def ell(cx: float, cy: float, rx: float, ry: float, fill, outline=None) -> None:
        (x0, y0), (x1, y1) = to_px(cx - rx, cy - ry), to_px(cx + rx, cy + ry)
        draw.ellipse([x0, y0, x1, y1], fill=fill, outline=outline)

    x0, y0 = to_px(-190, 1050)
    x1, y1 = to_px(190, 1600)
    draw.rectangle([x0, y0, x1, y1], fill=shade)  # neck
    ell(-480, 640, 55, 110, shade)  # ears
    ell(480, 640, 55, 110, shade)
    ell(0, 330, 480, 560, skin)  # skull / forehead
    ell(0, 800, 450, 500, skin)  # jaw / chin
    for sx in (-1, 1):
        ell(sx * 175, 520, 72, 34, (255, 255, 255))  # eyes
        ell(sx * 175, 520, 26, 26, dark)
        a, b = to_px(sx * 175 - 90, 455), to_px(sx * 175 + 90, 440)
        draw.line([a, b] if sx > 0 else [to_px(sx * 175 - 90, 440), to_px(sx * 175 + 90, 455)], fill=dark, width=max(2, int((b[0] - a[0]) * 0.1)))
    n0, n1 = to_px(0, 560), to_px(0, 850)
    draw.line([n0, n1], fill=shade, width=max(2, int(abs(to_px(30, 0)[0] - to_px(0, 0)[0]))))
    ell(0, 1030, 135, 24, (196, 120, 116))  # mouth


def _render_scene(asset: Image.Image, placement: dict, view: tuple[float, float, float, float], width_px: int) -> Image.Image:
    vx, vy, vw, vh = view
    scale = width_px / vw
    height_px = round(vh * scale)
    ss = 2  # supersample the vector-ish face for clean edges
    canvas = Image.new("RGBA", (width_px * ss, height_px * ss), (238, 240, 245, 255))

    def to_px(x: float, y: float) -> tuple[float, float]:
        return (x - vx) * scale * ss, (y - vy) * scale * ss

    _draw_template_face(ImageDraw.Draw(canvas), to_px)
    left, top, w, h = layout_on_template(placement)
    px, py = to_px(left, top)
    target = (max(1, round(w * scale * ss)), max(1, round(h * scale * ss)))
    canvas.alpha_composite(_resize(asset, target), (round(px), round(py)))
    return canvas.resize((width_px, height_px), Image.Resampling.LANCZOS)


def _scene_views(placement: dict) -> tuple[tuple[float, float, float, float], tuple[float, float, float, float]]:
    left, top, w, h = layout_on_template(placement)
    x0 = min(-FACE_W * 0.62, left) - 60
    x1 = max(FACE_W * 0.62, left + w) + 60
    y0 = min(-120.0, top) - 60
    y1 = max(FACE_H * 1.15, top + h) + 60
    preview = (x0, y0, x1 - x0, y1 - y0)
    side = max(w, h, FACE_W * 1.05) * 1.12
    cx, cy = left + w / 2, top + h / 2
    return preview, (cx - side / 2, cy - side / 2, side, side)


def render_previews(asset: Image.Image, placement: dict) -> tuple[bytes, bytes]:
    """(thumbnail WEBP, preview WEBP) of [asset] placed on the template face by [placement]."""
    preview_view, thumb_view = _scene_views(placement)
    preview = _render_scene(asset, placement, preview_view, PREVIEW_WIDTH)
    thumb = _render_scene(asset, placement, thumb_view, THUMB_SIDE)
    return _encode(thumb, 82), _encode(preview, 82)


def load_asset_webp(data: bytes) -> Image.Image:
    """Reads back an asset this module wrote (trusted, but still bounded)."""
    im = Image.open(io.BytesIO(data))
    if im.format != "WEBP" or im.width * im.height > MAX_PIXELS:
        raise ImageRejected("corrupt_image", "The stored picture could not be read.")
    return im.convert("RGBA")


# ---------------------------------------------------------------- the pipeline


def process_filter_image(data: bytes, *, name_hint: str | None = None, kind: Kind | None = None) -> ProcessedFilter:
    """Validate, clean, measure and render one uploaded picture. Raises `ImageRejected`."""
    source, source_format = _open(data)
    source_size = source.size
    im = _trim(source)
    warnings: list[str] = []

    longest = max(im.size)
    if longest > MAX_ASSET_SIDE:
        ratio = MAX_ASSET_SIDE / longest
        im = _resize(im, (max(1, round(im.width * ratio)), max(1, round(im.height * ratio))))
    elif longest < 256:
        warnings.append("The picture is small (under 256 px); it may look soft on the camera.")

    mask = Mask.from_alpha(im.getchannel("A"))
    guess = guess_kind(mask, name_hint)
    aspect = im.height / im.width
    placement = analyze_mask(mask, aspect, name_hint=name_hint, kind=kind)
    chosen: Kind = placement["kind"]
    other: Kind = "beard" if chosen == "hair" else "hair"
    alternative = analyze_mask(mask, aspect, name_hint=name_hint, kind=other)

    needs_review = kind is None and guess.confidence < LOW_CONFIDENCE
    if needs_review:
        warnings.append(f"Not sure whether this is a {guess.kind}. Please check the detected type before publishing.")
    if placement["ref_w"] < 0.2:
        warnings.append("The picture is very narrow; it may not line up well on faces.")

    # A record the app would refuse (and silently replace with its built-in layout) must never be stored.
    for label, record in (("placement", placement), ("alternative placement", alternative)):
        problems = validate_placement(record)
        if problems:
            raise ImageRejected("placement_invalid", f"The generated {label} is not usable: {problems[0]}")

    thumbnail_webp, preview_webp = render_previews(im, placement)

    return ProcessedFilter(
        kind=chosen,
        kind_confidence=placement["kind_confidence"],
        needs_review=needs_review,
        placement=placement,
        alternative_placement=alternative,
        asset_webp=_encode(im, 86),
        thumbnail_webp=thumbnail_webp,
        preview_webp=preview_webp,
        asset_size=im.size,
        source_size=source_size,
        warnings=warnings,
        source_format=source_format,
    )
