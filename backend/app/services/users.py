import logging
import re
import uuid

from psycopg import Connection

from app.config import Settings
from app.core.exceptions import AppError, ConflictError, ForbiddenError, NotFoundError, UnprocessableError
from app.integrations.auth_admin import AuthAdminClient
from app.integrations.storage import StorageClient
from app.models.user import CurrentUser
from app.repositories.base import Row
from app.repositories.feedback import FeedbackRepository
from app.repositories.profiles import ProfileRepository
from app.repositories.user_preferences import UserPreferencesRepository
from app.schemas.catalog import UploadUrlOut
from app.schemas.users import (
    AccountDeletionRequest,
    LanguageOut,
    LanguageUpdate,
    MeOut,
    Permissions,
    PhotoPathUpdate,
    PhotoUploadRequest,
    PreferencesOut,
    PreferencesUpdate,
    ProfileOut,
    ProfileUpdate,
    TokenVerification,
)
from app.services.app_config import safe_filename

logger = logging.getLogger(__name__)
_FILE_RE = re.compile(r"^[A-Za-z0-9][A-Za-z0-9._-]{0,200}$")


class UserService:
    def __init__(
        self, conn: Connection[Row], storage: StorageClient, settings: Settings, auth_admin: AuthAdminClient
    ) -> None:
        self.conn = conn
        self.profiles = ProfileRepository(conn)
        self.preferences = UserPreferencesRepository(conn)
        self.storage = storage
        self.settings = settings
        self.auth_admin = auth_admin

    @property
    def _bucket(self) -> str:
        return self.settings.supabase_bucket_profile_photos

    @staticmethod
    def me(user: CurrentUser) -> MeOut:
        return MeOut(
            id=user.id,
            email=user.email,
            role=user.role,
            is_admin=user.is_admin,
            is_active=user.is_active,
            created_at=user.created_at,
        )

    @staticmethod
    def verification(user: CurrentUser) -> TokenVerification:
        return TokenVerification(
            user_id=user.id,
            email=user.email,
            role=user.role,
            is_admin=user.is_admin,
            token_expires_at=user.token_expires_at,
        )

    @staticmethod
    def permissions(user: CurrentUser) -> Permissions:
        return Permissions(
            user_id=user.id,
            role=user.role,
            is_customer=user.role == "customer",
            is_admin=user.is_admin,
            is_active=user.is_active,
        )

    def _profile_out(self, row: Row) -> ProfileOut:
        photo_url = None
        if row.get("photo_path"):
            try:
                photo_url = self.storage.sign_download(self._bucket, row["photo_path"], self.settings.signed_url_ttl_seconds)
            except AppError as exc:  # a missing/unsignable photo must not break the profile
                logger.warning("Could not sign the profile photo URL: %s", exc.code)
        return ProfileOut.model_validate({**row, "photo_url": photo_url})

    def get_profile(self, user: CurrentUser) -> ProfileOut:
        row = self.profiles.get_self(user.id)
        if row is None:
            raise NotFoundError("Profile not found.", code="profile_not_found")
        return self._profile_out(row)

    def update_profile(self, user: CurrentUser, body: ProfileUpdate) -> ProfileOut:
        values = body.model_dump(exclude_unset=True)
        # A null name/language means "not provided"; the optional details can be cleared with null.
        for required in ("full_name", "language_code"):
            if values.get(required) is None:
                values.pop(required, None)
        if not values:
            return self.get_profile(user)
        row = self.profiles.update_self(user.id, values)
        if row is None:
            raise NotFoundError("Profile not found.", code="profile_not_found")
        return self._profile_out(row)

    # ------------------------------------------------------------ profile photo
    def create_photo_upload(self, user: CurrentUser, body: PhotoUploadRequest) -> UploadUrlOut:
        path = f"{user.id}/photo-{uuid.uuid4().hex[:8]}-{safe_filename(body.filename)}"
        signed = self.storage.create_upload_url(self._bucket, path)
        return UploadUrlOut(bucket=self._bucket, path=path, upload_url=signed.upload_url, token=signed.token)

    def set_photo(self, user: CurrentUser, body: PhotoPathUpdate) -> ProfileOut:
        current = self.profiles.get_self(user.id)
        if current is None:
            raise NotFoundError("Profile not found.", code="profile_not_found")
        path = body.photo_path
        prefix = f"{user.id}/"
        if not path.startswith(prefix) or not _FILE_RE.match(path[len(prefix) :]):
            raise UnprocessableError(f"photo_path must look like '{prefix}<file name>'.", code="invalid_asset_path")
        if not self.storage.exists(self._bucket, path):
            raise UnprocessableError("No uploaded photo found at this path. Upload it first.", code="asset_not_uploaded")
        row = self.profiles.set_photo_path(user.id, path)
        if current["photo_path"] and current["photo_path"] != path:
            self._remove_photo_object(current["photo_path"])
        return self._profile_out(row)

    def remove_photo(self, user: CurrentUser) -> ProfileOut:
        current = self.profiles.get_self(user.id)
        if current is None:
            raise NotFoundError("Profile not found.", code="profile_not_found")
        row = self.profiles.set_photo_path(user.id, None)
        if current["photo_path"]:
            self._remove_photo_object(current["photo_path"])
        return self._profile_out(row)

    def _remove_photo_object(self, path: str) -> None:
        try:
            self.storage.remove(self._bucket, [path])
        except AppError as exc:  # the profile no longer points at it; an orphaned file is harmless
            logger.warning("Could not remove a profile photo file: %s", exc.code)

    # ------------------------------------------------------------ preferences
    def get_preferences(self, user: CurrentUser) -> PreferencesOut:
        return PreferencesOut(**self.preferences.get(user.id))

    def update_preferences(self, user: CurrentUser, body: PreferencesUpdate) -> PreferencesOut:
        values = {k: v for k, v in body.model_dump(exclude_unset=True).items() if v is not None}
        if not values:
            return self.get_preferences(user)
        return PreferencesOut(**self.preferences.update(user.id, values))

    # ------------------------------------------------------------ account deletion
    def delete_account(self, user: CurrentUser, body: AccountDeletionRequest) -> None:
        """Permanently delete the signed-in customer's account.

        The profile and everything it owns (subscriptions, referrals, devices, notification
        deliveries, preferences) go with the auth user through ON DELETE CASCADE. Usage events and
        feedback are kept without the link to the person. Billing at the app store is NOT cancelled
        by this; the app tells the user to cancel it there.
        """
        if user.is_admin:
            raise ConflictError(
                "Administrator accounts cannot be deleted here. Ask another administrator to change the role first.",
                code="admin_account_cannot_be_deleted",
            )
        if not user.email:
            raise UnprocessableError("This account has no email address to confirm with.", code="no_email")
        # 403, not 401: a wrong password must not be mistaken for an expired session by the app.
        if not self.auth_admin.verify_password(user.email, body.password.get_secret_value()):
            raise ForbiddenError("The password is incorrect.", code="invalid_password")

        current = self.profiles.get_self(user.id)
        FeedbackRepository(self.conn).clear_contact_email(user.id)
        self.auth_admin.delete_user(user.id)
        if current and current["photo_path"]:
            self._remove_photo_object(current["photo_path"])
        logger.info("A customer account was deleted at the user's request.")

    def get_language(self, user: CurrentUser) -> LanguageOut:
        return LanguageOut(language_code=self.get_profile(user).language_code)

    def set_language(self, user: CurrentUser, body: LanguageUpdate) -> LanguageOut:
        row = self.profiles.update_self(user.id, {"language_code": body.language_code})
        if row is None:
            raise NotFoundError("Profile not found.", code="profile_not_found")
        return LanguageOut(language_code=row["language_code"])
