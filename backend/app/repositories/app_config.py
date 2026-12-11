from typing import Any

from app.repositories.base import Repository, Row

SETTINGS_EDITABLE = frozenset(
    {
        "app_name", "logo_path", "support_email", "website_url", "facebook_url", "instagram_url",
        "twitter_url", "youtube_url", "terms_url", "privacy_url", "maintenance_mode", "maintenance_message",
        "min_supported_version_android", "min_supported_version_ios", "latest_version_android",
        "latest_version_ios", "force_update", "update_message", "store_url_android", "store_url_ios",
    }
)  # fmt: skip


class AppSettingsRepository(Repository):
    def get(self) -> Row:
        # The migration seeds the row; re-creating it is a harmless safety net.
        self.run("insert into public.app_settings (id) values (1) on conflict do nothing")
        return self.one("select * from public.app_settings where id = 1")

    def update(self, values: dict[str, Any], admin_id) -> Row:
        columns = [c for c in values if c in SETTINGS_EDITABLE]
        assignments = ", ".join([*(f"{c} = %s" for c in columns), "updated_by = %s", "updated_at = now()"])
        return self.one(
            f"update public.app_settings set {assignments} where id = 1 returning *",
            [*(values[c] for c in columns), admin_id],
        )


_LANGUAGE_SELECT = """l.code, l.name, l.native_name, l.is_active, l.is_default, l.sort_order,
    (select count(*) from public.profiles p where p.language_code = l.code) as users,
    l.created_at, l.updated_at"""


class LanguageRepository(Repository):
    def list_all(self) -> list[Row]:
        return self.all(f"select {_LANGUAGE_SELECT} from public.app_languages l order by l.sort_order, l.name")

    def list_active(self) -> list[Row]:
        return self.all(
            """select code, name, native_name, is_default from public.app_languages
               where is_active order by sort_order, name"""
        )

    def get(self, code: str) -> Row | None:
        return self.one(f"select {_LANGUAGE_SELECT} from public.app_languages l where l.code = %s", [code])

    def create(self, code: str, name: str, native_name: str | None, sort_order: int) -> None:
        self.run(
            "insert into public.app_languages (code, name, native_name, sort_order) values (%s, %s, %s, %s)",
            [code, name, native_name, sort_order],
        )

    def update(self, code: str, values: dict[str, Any]) -> None:
        columns = [c for c in values if c in {"name", "native_name", "sort_order", "is_active"}]
        if columns:
            self.run(
                f"update public.app_languages set {', '.join(f'{c} = %s' for c in columns)} where code = %s",
                [*(values[c] for c in columns), code],
            )

    def make_default(self, code: str) -> None:
        # Two statements: the partial unique index allows only one default at any moment.
        self.run("update public.app_languages set is_default = false where is_default and code <> %s", [code])
        self.run("update public.app_languages set is_default = true where code = %s", [code])

    def delete(self, code: str) -> int:
        return self.run("delete from public.app_languages where code = %s", [code])
