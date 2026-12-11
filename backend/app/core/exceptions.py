"""Application exception hierarchy.

Raise these from services/repositories/endpoints. They are converted into the
standard error envelope by `app.core.error_handlers`.
"""

from typing import Any


class AppError(Exception):
    status_code: int = 500
    code: str = "internal_error"
    message: str = "An unexpected error occurred."
    headers: dict[str, str] | None = None

    def __init__(
        self,
        message: str | None = None,
        *,
        code: str | None = None,
        details: Any = None,
    ) -> None:
        self.message = message or self.message
        self.code = code or self.code
        self.details = details
        super().__init__(self.message)


class BadRequestError(AppError):
    status_code = 400
    code = "bad_request"
    message = "The request could not be processed."


class UnauthorizedError(AppError):
    status_code = 401
    code = "unauthorized"
    message = "Authentication is required."
    headers = {"WWW-Authenticate": "Bearer"}


class ForbiddenError(AppError):
    status_code = 403
    code = "forbidden"
    message = "You do not have permission to perform this action."


class NotFoundError(AppError):
    status_code = 404
    code = "not_found"
    message = "The requested resource was not found."


class ConflictError(AppError):
    status_code = 409
    code = "conflict"
    message = "The request conflicts with the current state of the resource."


class TooManyRequestsError(AppError):
    status_code = 429
    code = "rate_limited"
    message = "Too many requests. Please try again later."


class UnprocessableError(AppError):
    status_code = 422
    code = "unprocessable"
    message = "The request is well-formed but cannot be applied."


class NotImplementedFeatureError(AppError):
    status_code = 501
    code = "not_implemented"
    message = "This feature is not available yet."


class BadGatewayError(AppError):
    status_code = 502
    code = "bad_gateway"
    message = "An upstream service failed."


class ServiceUnavailableError(AppError):
    status_code = 503
    code = "service_unavailable"
    message = "The service is temporarily unavailable."
