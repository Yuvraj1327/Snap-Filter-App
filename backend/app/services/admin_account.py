"""The signed-in admin's own profile, avatar and preferences."""

import logging
import re
import uuid

from psycopg import Connection

from app.config import Settings
from app.core.exceptions import AppError, NotFoundError, UnprocessableError
from app.integrations.storage import StorageClient
from app.models.user import CurrentUser
from app.repositories.admin_account import AdminAccountRepository
from app.repositories.base import Row
from app.schemas.admin_extra import (
    AdminPreferences,
    AdminPreferencesUpdate,
    AdminProfileOut,
    AdminProfileUpdate,
    AvatarUploadRequest,
)
from app.schemas.catalog import UploadUrlOut
from app.services.app_config import safe_filename

logger = logging.getLogger(__name__)
_FILE_RE = re.compile(r"^[A-Za-z0-9][A-Za-z0-9._-]{0,200}$")


class AdminAccountService:
    def __init__(
        self, conn: Connection[Row], storage: StorageClient, settings: Settings, email_configured: bool = False
    ) -> None:
        self.repo = AdminAccountRepository(conn)
        self.storage = storage
        self.settings = settings
        self.email_configured = email_configured

    @property
    def _bucket(self) -> str:
        return self.settings.supabase_bucket_admin_avatars

    def _avatar_url(self, path: str | None) -> str | None:
        if not path:
            return None
        try:
            return self.storage.sign_download(self._bucket, path, self.settings.signed_url_ttl_seconds)
        except AppError as exc:
            logger.warning("Could not sign the avatar URL: %s", exc.code)
            return None

    def profile(self, admin: CurrentUser) -> AdminProfileOut:
        row = self.repo.profile(admin.id)
        if row is None:
            raise NotFoundError("Profile not found.", code="profile_not_found")
        return AdminProfileOut(**row, avatar_url=self._avatar_url(row["avatar_path"]))

    def update_profile(self, admin: CurrentUser, body: AdminProfileUpdate) -> AdminProfileOut:
        current = self.profile(admin)
        values = body.model_dump(exclude_unset=True)
        if values.get("full_name") is None:
            values.pop("full_name", None)
        new_avatar = values.get("avatar_path")
        if "avatar_path" in values and new_avatar is not None and new_avatar != current.avatar_path:
            prefix = f"{admin.id}/"
            if not new_avatar.startswith(prefix) or not _FILE_RE.match(new_avatar[len(prefix) :]):
                raise UnprocessableError(
                    f"avatar_path must look like '{prefix}<file name>'.", code="invalid_asset_path"
                )
            if not self.storage.exists(self._bucket, new_avatar):
                raise UnprocessableError(
                    "No uploaded picture found at this path. Upload it first.", code="asset_not_uploaded"
                )
        self.repo.update_profile(admin.id, values)
        if "avatar_path" in values and current.avatar_path and values["avatar_path"] != current.avatar_path:
            try:
                self.storage.remove(self._bucket, [current.avatar_path])
            except AppError as exc:
                logger.warning("Could not remove the old avatar: %s", exc.code)
        return self.profile(admin)

    def create_avatar_upload(self, admin: CurrentUser, body: AvatarUploadRequest) -> UploadUrlOut:
        path = f"{admin.id}/avatar-{uuid.uuid4().hex[:8]}-{safe_filename(body.filename)}"
        signed = self.storage.create_upload_url(self._bucket, path)
        return UploadUrlOut(bucket=self._bucket, path=path, upload_url=signed.upload_url, token=signed.token)

    def preferences(self, admin: CurrentUser) -> AdminPreferences:
        return AdminPreferences(**self.repo.preferences(admin.id), email_delivery_configured=self.email_configured)

    def update_preferences(self, admin: CurrentUser, body: AdminPreferencesUpdate) -> AdminPreferences:
        values = {k: v for k, v in body.model_dump(exclude_unset=True).items() if v is not None}
        self.repo.preferences(admin.id)  # ensure the row exists
        self.repo.update_preferences(admin.id, values)
        return self.preferences(admin)
