from psycopg import Connection

from app.core.exceptions import NotFoundError
from app.models.user import CurrentUser
from app.repositories.base import Row
from app.repositories.profiles import ProfileRepository
from app.schemas.users import (
    LanguageOut,
    LanguageUpdate,
    MeOut,
    Permissions,
    ProfileOut,
    ProfileUpdate,
    TokenVerification,
)


class UserService:
    def __init__(self, conn: Connection[Row]) -> None:
        self.profiles = ProfileRepository(conn)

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

    def get_profile(self, user: CurrentUser) -> ProfileOut:
        row = self.profiles.get(user.id)
        if row is None:
            raise NotFoundError("Profile not found.", code="profile_not_found")
        return ProfileOut.model_validate(row)

    def update_profile(self, user: CurrentUser, body: ProfileUpdate) -> ProfileOut:
        values = {k: v for k, v in body.model_dump().items() if v is not None}
        if not values:
            return self.get_profile(user)
        row = self.profiles.update_self(user.id, values)
        if row is None:
            raise NotFoundError("Profile not found.", code="profile_not_found")
        return ProfileOut.model_validate(row)

    def get_language(self, user: CurrentUser) -> LanguageOut:
        return LanguageOut(language_code=self.get_profile(user).language_code)

    def set_language(self, user: CurrentUser, body: LanguageUpdate) -> LanguageOut:
        row = self.profiles.update_self(user.id, {"language_code": body.language_code})
        if row is None:
            raise NotFoundError("Profile not found.", code="profile_not_found")
        return LanguageOut(language_code=row["language_code"])
