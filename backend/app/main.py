import logging
from collections.abc import AsyncIterator
from contextlib import asynccontextmanager

from fastapi import FastAPI
from fastapi.middleware.cors import CORSMiddleware

from app.api import health
from app.api.v1.router import api_router as api_v1_router
from app.config import Settings, get_settings
from app.core.error_handlers import register_error_handlers
from app.core.logging import configure_logging
from app.core.security import TokenVerifier
from app.database import create_pool
from app.integrations.auth_admin import AuthAdminClient, create_auth_admin
from app.integrations.purchases import PurchaseVerifier, create_purchase_verifier
from app.integrations.push import PushProvider, create_push_provider
from app.integrations.storage import StorageClient, create_storage_client

logger = logging.getLogger(__name__)

API_DESCRIPTION = """
Backend for the New Looks app (customer mobile app + admin panel).

**Authentication:** sign up / log in with **Supabase Auth**, then send the returned access token as
`Authorization: Bearer <token>`. Use *Authorize* above to try authenticated endpoints.

**Responses:** single resources are returned as-is, lists as `{items, total, page, page_size}`,
errors as `{"error": {"code", "message", "details"}}`.
"""


def create_app(
    settings: Settings | None = None,
    *,
    storage: StorageClient | None = None,
    push_provider: PushProvider | None = None,
    purchase_verifier: PurchaseVerifier | None = None,
    token_verifier: TokenVerifier | None = None,
    auth_admin: AuthAdminClient | None = None,
) -> FastAPI:
    """Application factory. The keyword arguments let tests substitute external services."""
    settings = settings or get_settings()
    configure_logging(settings.log_level)
    if settings.is_production and (problems := settings.production_problems()):
        raise RuntimeError("Refusing to start with an unsafe production configuration:\n- " + "\n- ".join(problems))

    @asynccontextmanager
    async def lifespan(app: FastAPI) -> AsyncIterator[None]:
        app.state.pool = create_pool(settings)
        try:
            yield
        finally:
            if app.state.pool is not None:
                app.state.pool.close()
            for service in (app.state.storage, app.state.auth_admin):
                close = getattr(service, "close", None)
                if close:
                    close()

    app = FastAPI(
        title=settings.app_name,
        version="1.0.0",
        description=API_DESCRIPTION,
        debug=settings.debug,
        lifespan=lifespan,
        # Interactive docs (Swagger UI / ReDoc / OpenAPI JSON) are disabled in production.
        docs_url=None if settings.is_production else "/docs",
        redoc_url=None if settings.is_production else "/redoc",
        openapi_url=None if settings.is_production else "/openapi.json",
    )

    # No network I/O here: the pool opens in `lifespan`.
    app.state.settings = settings
    app.state.pool = None
    app.state.token_verifier = token_verifier or TokenVerifier(settings)
    app.state.storage = storage if storage is not None else create_storage_client(settings)
    app.state.push_provider = push_provider if push_provider is not None else create_push_provider(settings)
    app.state.purchase_verifier = purchase_verifier or create_purchase_verifier(settings)
    app.state.auth_admin = auth_admin if auth_admin is not None else create_auth_admin(settings)

    app.add_middleware(
        CORSMiddleware,
        allow_origins=settings.cors_origin_list,
        allow_origin_regex=settings.cors_origin_regex,
        allow_credentials=True,
        allow_methods=["GET", "POST", "PUT", "PATCH", "DELETE", "OPTIONS"],
        allow_headers=["Authorization", "Content-Type", "Accept"],
    )

    register_error_handlers(app)

    app.include_router(health.router)
    app.include_router(api_v1_router, prefix=settings.api_v1_prefix)
    return app


app = create_app()
