"""Centralised backend configuration.

All settings come from environment variables (or a local `.env` file, see
`.env.example`). Nothing is hardcoded; secrets are typed as `SecretStr` so they
are masked in logs and reprs.

The Supabase service-role key and the database URL exist ONLY here, on the
server. They must never be sent to the Flutter app or the React admin panel.
"""

from functools import lru_cache
from typing import Literal

from pydantic import Field, SecretStr
from pydantic_settings import BaseSettings, SettingsConfigDict


class Settings(BaseSettings):
    model_config = SettingsConfigDict(
        env_file=".env",
        env_file_encoding="utf-8",
        extra="ignore",
    )

    # --- Application -------------------------------------------------------
    app_name: str = "New Looks API"
    app_env: Literal["dev", "staging", "prod"] = "dev"
    debug: bool = False
    log_level: str = "INFO"
    api_v1_prefix: str = "/api/v1"

    # Comma-separated list of allowed browser origins (React admin, website).
    # The Flutter mobile app is not a browser and is not subject to CORS.
    cors_origins: str = "http://localhost:5173"
    # Development convenience: also allow `http(s)://localhost`, `127.0.0.1` and `[::1]` on ANY port, because
    # `flutter run -d chrome` picks a random port for the mobile app. It is ignored in production
    # (APP_ENV=prod), where only CORS_ORIGINS applies. Set to false to turn it off in dev too.
    cors_allow_local_dev_origins: bool = True

    # --- Supabase ----------------------------------------------------------
    supabase_url: str = ""
    supabase_anon_key: str = ""
    # Server-only secrets. Never expose to any client application.
    supabase_service_role_key: SecretStr = SecretStr("")
    # HS256 projects: the legacy JWT secret. Projects using asymmetric signing
    # keys leave this empty and tokens are verified against the JWKS endpoint.
    supabase_jwt_secret: SecretStr = SecretStr("")
    # Optional overrides; default to the values Supabase Auth issues.
    supabase_jwt_issuer: str = ""
    supabase_jwt_audience: str = "authenticated"

    # Postgres connection string (Dashboard -> Connect). Server-only secret.
    supabase_db_url: SecretStr = SecretStr("")
    db_pool_min_size: int = Field(default=1, ge=0)
    db_pool_max_size: int = Field(default=10, ge=1)
    db_pool_timeout_seconds: float = Field(default=10.0, gt=0)

    # Private storage buckets created by supabase/migrations.
    supabase_bucket_filter_assets: str = "filter-assets"
    supabase_bucket_filter_previews: str = "filter-previews"
    supabase_bucket_filter_originals: str = "filter-originals"  # untouched uploads, admin-only
    supabase_bucket_app_branding: str = "app-branding"
    supabase_bucket_admin_avatars: str = "admin-avatars"
    supabase_bucket_profile_photos: str = "profile-photos"
    signed_url_ttl_seconds: int = Field(default=3600, ge=60, le=86400)

    # --- Push notifications ------------------------------------------------
    # "none" = no provider (admin "send" answers 503, nothing is faked).
    # "fcm"  = Firebase Cloud Messaging HTTP v1 (covers Android directly and iOS
    #          through APNs; the APNs key is uploaded in the Firebase console).
    push_provider: Literal["none", "fcm"] = "none"
    # Firebase service-account JSON. Provide the file path OR the JSON text. Server-only secret.
    fcm_service_account_file: str = ""
    fcm_service_account_json: SecretStr = SecretStr("")
    # Optional: defaults to the project_id inside the service-account JSON.
    fcm_project_id: str = ""

    # --- In-app purchase verification ----------------------------------------
    # Each store is verified independently; a store without credentials answers
    # 501 purchase_verification_not_configured and never creates a subscription.
    # Google Play: Android package name + a Play Console API service account
    # (Users & permissions -> "View financial data" for the app).
    google_play_package_name: str = ""
    google_play_service_account_file: str = ""
    google_play_service_account_json: SecretStr = SecretStr("")
    # Apple App Store Server API (App Store Connect -> Users and Access -> Integrations
    # -> In-App Purchase key). The .p8 private key is a server-only secret.
    apple_bundle_id: str = ""
    apple_issuer_id: str = ""
    apple_key_id: str = ""
    apple_private_key_file: str = ""
    apple_private_key: SecretStr = SecretStr("")
    # App Review and TestFlight purchases are sandbox transactions that reach the
    # production backend, so production lookups fall back to sandbox by default.
    apple_allow_sandbox: bool = True

    @property
    def cors_origin_list(self) -> list[str]:
        return [o.strip() for o in self.cors_origins.split(",") if o.strip()]

    @property
    def cors_origin_regex(self) -> str | None:
        """Extra origins accepted by CORS: local development only, never in production."""
        if self.is_production or not self.cors_allow_local_dev_origins:
            return None
        return r"^https?://(localhost|127\.0\.0\.1|\[::1\])(:\d{1,5})?$"

    @property
    def is_production(self) -> bool:
        return self.app_env == "prod"

    def production_problems(self) -> list[str]:
        """Settings that would make a production deployment unsafe or non-functional.

        Only checked when APP_ENV=prod (see `create_app`): the server refuses to start rather than
        run with development defaults. Messages never contain secret values.
        """
        problems: list[str] = []
        if not self.supabase_url.startswith("https://"):
            problems.append("SUPABASE_URL must be set to the project's https URL.")
        if not self.supabase_db_url.get_secret_value():
            problems.append("SUPABASE_DB_URL must be set.")
        if not self.supabase_service_role_key.get_secret_value():
            problems.append("SUPABASE_SERVICE_ROLE_KEY must be set (storage uploads and signed URLs).")
        origins = self.cors_origin_list
        if not origins:
            problems.append("CORS_ORIGINS must list the admin panel / website origins.")
        for origin in origins:
            host = origin.split("://", 1)[-1].split("/", 1)[0].split(":", 1)[0].lower()
            if origin == "*" or host in {"localhost", "127.0.0.1", "0.0.0.0", "[::1]"}:
                problems.append(f"CORS_ORIGINS must not contain '{origin}' in production.")
            elif not origin.startswith("https://"):
                problems.append(f"CORS_ORIGINS entries must be https URLs in production ('{origin}').")
        if self.debug:
            problems.append("DEBUG must be false in production.")
        return problems

    @property
    def supabase_base_url(self) -> str:
        return self.supabase_url.rstrip("/")

    @property
    def jwt_issuer(self) -> str:
        if self.supabase_jwt_issuer:
            return self.supabase_jwt_issuer
        return f"{self.supabase_base_url}/auth/v1" if self.supabase_url else ""

    @property
    def jwks_url(self) -> str:
        return f"{self.supabase_base_url}/auth/v1/.well-known/jwks.json" if self.supabase_url else ""


@lru_cache
def get_settings() -> Settings:
    return Settings()
