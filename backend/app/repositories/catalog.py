from typing import Any
from uuid import UUID

from app.repositories.base import Repository, Row, Where, like_pattern

CATEGORY_EDITABLE = frozenset({"name", "description", "sort_order"})
FILTER_EDITABLE = frozenset(
    {
        "category_id",
        "name",
        "description",
        "sort_order",
        "asset_path",
        "thumbnail_path",
        "preview_path",
        "kind",
        "placement",
        "asset_meta",
        "original_path",  # written by the backend only (FilterUpdate has no such field)
        "provider",
        "lens_id",
        "lens_group_id",
        "model_meta",  # custom_3d: written by the backend only (the analysis of the stored GLB)
        "model_sha256",
        "model_bytes",
    }
)

_FILTER_JOIN = "public.filters f join public.filter_categories c on c.id = f.category_id"
_CUSTOMER_COLUMNS = """
    f.id, f.name, f.description, f.category_id, c.name as category_name,
    f.thumbnail_path, f.preview_path, f.asset_path, f.sort_order, f.updated_at, f.kind, f.placement,
    f.provider, f.lens_id, f.lens_group_id, f.model_meta, f.model_sha256, f.model_bytes
"""
_ADMIN_COLUMNS = """
    f.id, f.category_id, c.name as category_name, f.name, f.description, f.asset_path,
    f.thumbnail_path, f.preview_path, f.sort_order, f.is_active, f.is_featured, f.featured_order,
    f.created_at, f.updated_at, f.kind, f.placement, f.asset_meta, f.original_path,
    f.provider, f.lens_id, f.lens_group_id, f.model_meta, f.model_sha256, f.model_bytes
"""


class CategoryRepository(Repository):
    # ---- customer: only active categories, counting only active filters ----
    def list_active(self, limit: int, offset: int) -> tuple[list[Row], int]:
        return self.page(
            """c.id, c.name, c.description, c.sort_order,
               (select count(*) from public.filters f where f.category_id = c.id and f.is_active) as filter_count""",
            "public.filter_categories c where c.is_active",
            [],
            "c.sort_order, c.name",
            limit,
            offset,
        )

    def get_active(self, category_id: UUID) -> Row | None:
        return self.one(
            """select c.id, c.name, c.description, c.sort_order,
                      (select count(*) from public.filters f where f.category_id = c.id and f.is_active) as filter_count
               from public.filter_categories c where c.id = %s and c.is_active""",
            [category_id],
        )

    # ---- admin ----
    _ADMIN_SELECT = """c.id, c.name, c.description, c.sort_order, c.is_active, c.created_at, c.updated_at,
                       (select count(*) from public.filters f where f.category_id = c.id) as filter_count"""

    def list_all(self, is_active: bool | None, limit: int, offset: int) -> tuple[list[Row], int]:
        w = Where()
        if is_active is not None:
            w.add("c.is_active = %s", is_active)
        return self.page(
            self._ADMIN_SELECT, f"public.filter_categories c {w.sql}", w.params, "c.sort_order, c.name", limit, offset
        )

    def get(self, category_id: UUID) -> Row | None:
        return self.one(f"select {self._ADMIN_SELECT} from public.filter_categories c where c.id = %s", [category_id])

    def find_by_name_word(self, word: str) -> UUID | None:
        """An existing category whose name contains `word` (e.g. 'hair', 'beard'); active ones first."""
        return self.scalar(
            "select id from public.filter_categories where name ilike %s order by is_active desc, sort_order, created_at limit 1",
            [like_pattern(word)],
        )

    def name_taken(self, name: str, exclude_id: UUID | None = None) -> bool:
        return bool(
            self.scalar(
                "select exists (select 1 from public.filter_categories where lower(name) = lower(%s) and id is distinct from %s)",
                [name, exclude_id],
            )
        )

    def create(self, name: str, description: str | None, sort_order: int) -> UUID:
        return self.scalar(
            "insert into public.filter_categories (name, description, sort_order) values (%s, %s, %s) returning id",
            [name, description, sort_order],
        )

    def update(self, category_id: UUID, values: dict[str, Any]) -> None:
        self.update_by_id("filter_categories", category_id, values, CATEGORY_EDITABLE, "id")

    def set_active(self, category_id: UUID, active: bool) -> None:
        self.run("update public.filter_categories set is_active = %s where id = %s", [active, category_id])

    def filter_count(self, category_id: UUID) -> int:
        return int(self.scalar("select count(*) from public.filters where category_id = %s", [category_id]))

    def delete(self, category_id: UUID) -> int:
        return self.run("delete from public.filter_categories where id = %s", [category_id])


class FilterRepository(Repository):
    # ---- customer: active filters in active categories only ----
    def list_active(
        self,
        *,
        category_id: UUID | None,
        q: str | None,
        limit: int,
        offset: int,
        provider: str | None = None,
    ) -> tuple[list[Row], int]:
        w = Where().add("f.is_active and c.is_active")
        if provider:
            w.add("f.provider = %s", provider)
        if category_id:
            w.add("f.category_id = %s", category_id)
        if q:
            pattern = like_pattern(q)
            w.add("(f.name ilike %s or f.description ilike %s or c.name ilike %s)", pattern, pattern, pattern)
        return self.page(
            _CUSTOMER_COLUMNS, f"{_FILTER_JOIN} {w.sql}", w.params, "c.sort_order, f.sort_order, f.name", limit, offset
        )

    def get_active(self, filter_id: UUID) -> Row | None:
        return self.one(
            f"select {_CUSTOMER_COLUMNS} from {_FILTER_JOIN} where f.id = %s and f.is_active and c.is_active",
            [filter_id],
        )

    # ---- admin: any status ----
    def list_all(
        self,
        *,
        category_id: UUID | None,
        is_active: bool | None,
        q: str | None,
        limit: int,
        offset: int,
        is_featured: bool | None = None,
        missing_files: bool = False,
    ) -> tuple[list[Row], int]:
        w = Where()
        if category_id:
            w.add("f.category_id = %s", category_id)
        if is_active is not None:
            w.add("f.is_active = %s", is_active)
        if is_featured is not None:
            w.add("f.is_featured = %s", is_featured)
        if missing_files:
            w.add("(f.asset_path is null or f.thumbnail_path is null or f.preview_path is null)")
        if q:
            pattern = like_pattern(q)
            w.add("(f.name ilike %s or f.description ilike %s)", pattern, pattern)
        return self.page(
            _ADMIN_COLUMNS, f"{_FILTER_JOIN} {w.sql}", w.params, "c.sort_order, f.sort_order, f.name", limit, offset
        )

    def get(self, filter_id: UUID) -> Row | None:
        return self.one(f"select {_ADMIN_COLUMNS} from {_FILTER_JOIN} where f.id = %s", [filter_id])

    def create(
        self,
        category_id: UUID,
        name: str,
        description: str | None,
        sort_order: int,
        provider: str = "overlay_2d",
        lens_id: str | None = None,
        lens_group_id: str | None = None,
    ) -> UUID:
        return self.scalar(
            """insert into public.filters (category_id, name, description, sort_order, provider, lens_id, lens_group_id)
               values (%s, %s, %s, %s, %s, %s, %s) returning id""",
            [category_id, name, description, sort_order, provider, lens_id, lens_group_id],
        )

    def update(self, filter_id: UUID, values: dict[str, Any]) -> None:
        self.update_by_id("filters", filter_id, values, FILTER_EDITABLE, "id")

    def set_active(self, filter_id: UUID, active: bool) -> None:
        self.run("update public.filters set is_active = %s where id = %s", [active, filter_id])

    def delete(self, filter_id: UUID) -> int:
        return self.run("delete from public.filters where id = %s", [filter_id])

    # ---- featured ----
    def list_featured(self) -> list[Row]:
        return self.all(
            f"""select f.id, f.name, c.name as category_name, f.thumbnail_path, f.is_active,
                       f.featured_order, f.featured_at
                from {_FILTER_JOIN} where f.is_featured order by f.featured_order, f.featured_at, f.name"""
        )

    def list_featured_active(self, limit: int) -> list[Row]:
        return self.all(
            f"""select {_CUSTOMER_COLUMNS} from {_FILTER_JOIN}
                where f.is_featured and f.is_active and c.is_active
                order by f.featured_order, f.featured_at, f.name limit %s""",
            [limit],
        )

    def set_featured(self, filter_id: UUID, featured: bool, order: int = 0) -> None:
        if featured:
            self.run(
                """update public.filters set is_featured = true, featured_order = %s,
                          featured_at = coalesce(featured_at, now()) where id = %s""",
                [order, filter_id],
            )
        else:
            self.run(
                "update public.filters set is_featured = false, featured_order = 0, featured_at = null where id = %s",
                [filter_id],
            )
