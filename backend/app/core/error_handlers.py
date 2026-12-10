"""Converts every failure into the standard error envelope.

    {"error": {"code": "not_found", "message": "...", "details": null}}

The Flutter app and the React admin panel both parse this single shape.
"""

import logging

import psycopg
import psycopg_pool
from fastapi import FastAPI, Request
from fastapi.encoders import jsonable_encoder
from fastapi.exceptions import RequestValidationError
from fastapi.responses import JSONResponse
from starlette.exceptions import HTTPException as StarletteHTTPException

from app.core.exceptions import AppError
from app.schemas.common import ErrorBody, ErrorResponse

logger = logging.getLogger(__name__)

_HTTP_CODES = {
    400: "bad_request",
    401: "unauthorized",
    403: "forbidden",
    404: "not_found",
    405: "method_not_allowed",
    409: "conflict",
    429: "rate_limited",
}


def _response(
    status_code: int,
    code: str,
    message: str,
    details: object | None = None,
    headers: dict[str, str] | None = None,
) -> JSONResponse:
    body = ErrorResponse(
        error=ErrorBody(code=code, message=message, details=jsonable_encoder(details))
    )
    return JSONResponse(status_code=status_code, content=body.model_dump(), headers=headers)


async def _app_error_handler(_: Request, exc: AppError) -> JSONResponse:
    return _response(exc.status_code, exc.code, exc.message, exc.details, exc.headers)


async def _http_exception_handler(_: Request, exc: StarletteHTTPException) -> JSONResponse:
    code = _HTTP_CODES.get(exc.status_code, "http_error")
    message = exc.detail if isinstance(exc.detail, str) else "Request failed."
    return _response(exc.status_code, code, message, headers=getattr(exc, "headers", None))


async def _validation_error_handler(_: Request, exc: RequestValidationError) -> JSONResponse:
    return _response(422, "validation_error", "Request validation failed.", exc.errors())


async def _integrity_error_handler(_: Request, exc: psycopg.IntegrityError) -> JSONResponse:
    # Safety net for races the services did not pre-check. Constraint names are
    # logged, never returned.
    logger.warning("Integrity error: %s", exc)
    if isinstance(exc, psycopg.errors.UniqueViolation):
        return _response(409, "conflict", "A record with these values already exists.")
    if isinstance(exc, psycopg.errors.ForeignKeyViolation):
        return _response(409, "conflict", "The record is referenced by, or refers to, another record.")
    return _response(422, "constraint_violation", "The data violates a database constraint.")


async def _database_unavailable_handler(_: Request, exc: Exception) -> JSONResponse:
    logger.error("Database unavailable: %s", exc)
    return _response(503, "database_unavailable", "The database is temporarily unavailable.")


async def _unhandled_error_handler(request: Request, exc: Exception) -> JSONResponse:
    # Log the full traceback server-side; never leak internals to the client.
    logger.exception("Unhandled error on %s %s", request.method, request.url.path)
    return _response(500, "internal_error", "An unexpected error occurred.")


def register_error_handlers(app: FastAPI) -> None:
    app.add_exception_handler(AppError, _app_error_handler)
    app.add_exception_handler(StarletteHTTPException, _http_exception_handler)
    app.add_exception_handler(RequestValidationError, _validation_error_handler)
    app.add_exception_handler(psycopg.IntegrityError, _integrity_error_handler)
    app.add_exception_handler(psycopg.OperationalError, _database_unavailable_handler)
    app.add_exception_handler(psycopg_pool.PoolTimeout, _database_unavailable_handler)
    app.add_exception_handler(Exception, _unhandled_error_handler)
