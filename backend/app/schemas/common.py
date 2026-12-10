"""Schemas shared by every API version.

Response conventions (all endpoints):
* single resource -> the object itself
* list            -> `Page[T]` = {items, total, page, page_size}
* no content      -> HTTP 204
* any error       -> `ErrorResponse`
"""

from typing import Annotated, Any, Generic, Literal, TypeVar

from pydantic import BaseModel, StringConstraints

T = TypeVar("T")

UserRole = Literal["customer", "admin"]
Platform = Literal["android", "ios"]
SubscriptionStatus = Literal["active", "cancelled", "expired"]

# Mirrors the profiles_language_code_format DB constraint.
LanguageCode = Annotated[str, StringConstraints(pattern=r"^[a-z]{2,3}(-[A-Za-z0-9]{2,8})?$")]
ShortName = Annotated[str, StringConstraints(strip_whitespace=True, min_length=1, max_length=100)]


class ErrorBody(BaseModel):
    code: str
    message: str
    details: Any | None = None


class ErrorResponse(BaseModel):
    """Standard error envelope returned for every non-2xx response."""

    error: ErrorBody


class Page(BaseModel, Generic[T]):
    items: list[T]
    total: int
    page: int
    page_size: int
