"""SQL for the Hairstyles and Beards & Moustaches sections. Read-mostly views over `public.filters` (nothing is copied)."""

from uuid import UUID

from app.repositories.base import Repository, Row, Where, like_pattern
from app.repositories.catalog import _ADMIN_COLUMNS, _FILTER_JOIN

# A beard-kind filter is a moustache when the admin said so; otherwise a 2D filter keeps its automatically detected style;
# everything else is a beard. Hairstyles have no style.
STYLE_SQL = """case when f.kind is distinct from 'beard' then null
                     else coalesce(f.beard_style, case when f.placement ->> 'style' = 'moustache' then 'moustache' else 'beard' end)
                end"""
_STYLE_COLUMNS = f"""{_ADMIN_COLUMNS}, f.beard_style, c.is_active as category_active, {STYLE_SQL} as style"""
_LENS = "('snap_lens', 'model_3d')"


class StyleRepository(Repository):
    def list_items(
        self,
        kind: str,
        *,
        style: str | None,
        published: bool | None,
        provider: str | None,
        q: str | None,
        limit: int,
        offset: int,
    ) -> tuple[list[Row], int]:
        w = Where().add("f.kind = %s", kind)
        if style:
            w.add(f"{STYLE_SQL} = %s", style)
        if published is not None:
            w.add("f.is_active = %s", published)
        if provider:
            w.add("f.provider = %s", provider)
        if q:
            pattern = like_pattern(q)
            w.add("(f.name ilike %s or f.description ilike %s)", pattern, pattern)
        return self.page(_STYLE_COLUMNS, f"{_FILTER_JOIN} {w.sql}", w.params, "f.created_at desc, f.name, f.id", limit, offset)

    def get(self, filter_id: UUID) -> Row | None:
        return self.one(f"select {_STYLE_COLUMNS} from {_FILTER_JOIN} where f.id = %s", [filter_id])

    def summary(self, kind: str) -> Row:
        return self.one(
            f"""select count(*) as total,
                       count(*) filter (where f.is_active) as published,
                       count(*) filter (where not f.is_active) as draft,
                       count(*) filter (where f.is_active and not c.is_active) as published_hidden,
                       count(*) filter (where f.provider = 'custom_3d') as models_3d,
                       count(*) filter (where f.provider = 'overlay_2d') as images_2d,
                       count(*) filter (where f.provider in {_LENS}) as lenses,
                       count(*) filter (where f.provider = 'custom_3d' and coalesce(f.model_meta ->> 'status', '') <> 'ok') as needs_attention,
                       count(*) filter (where f.provider = 'custom_3d' and coalesce(f.model_meta ->> 'thumbnail', '') <> 'human_preview') as without_human_photo
                from {_FILTER_JOIN} where f.kind = %s""",
            [kind],
        )

    def style_counts(self) -> list[Row]:
        return self.all(
            f"""select {STYLE_SQL} as style, count(*) as total,
                       count(*) filter (where f.is_active) as published,
                       count(*) filter (where not f.is_active) as draft
                from {_FILTER_JOIN} where f.kind = 'beard' group by 1"""
        )

    def app_totals(self) -> Row:
        return self.one(
            f"""select count(*) as total,
                       count(*) filter (where kind = 'hair') as hair,
                       count(*) filter (where kind = 'beard') as beard,
                       count(*) filter (where kind is null) as unclassified,
                       count(*) filter (where is_active) as published,
                       count(*) filter (where not is_active) as draft,
                       count(*) filter (where provider = 'custom_3d') as models_3d,
                       count(*) filter (where provider = 'overlay_2d') as images_2d,
                       count(*) filter (where provider in {_LENS}) as lenses
                from public.filters"""
        )

    def list_unclassified(
        self, *, published: bool | None, provider: str | None, q: str | None, limit: int, offset: int
    ) -> tuple[list[Row], int]:
        w = Where().add("f.kind is null")
        if published is not None:
            w.add("f.is_active = %s", published)
        if provider:
            w.add("f.provider = %s", provider)
        if q:
            pattern = like_pattern(q)
            w.add("(f.name ilike %s or f.description ilike %s)", pattern, pattern)
        return self.page(_STYLE_COLUMNS, f"{_FILTER_JOIN} {w.sql}", w.params, "f.created_at desc, f.name, f.id", limit, offset)

    def classify(self, filter_id: UUID, kind: str, beard_style: str | None) -> bool:
        """Sets the type of a filter that has none. Never changes one that already has a type (returns False then)."""
        row = self.one(
            "update public.filters set kind = %s, beard_style = %s where id = %s and kind is null returning id",
            [kind, beard_style, filter_id],
        )
        return row is not None

    def unclassified(self) -> int:
        return int(self.scalar("select count(*) from public.filters where kind is null"))

    # ---- duplicate guards (checked while holding `lock`) ----
    def lock(self, kind: str) -> None:
        """Serialises creations/renames of one kind until the surrounding transaction ends, so two uploads cannot both pass the
        duplicate check."""
        self.run("select pg_advisory_xact_lock(hashtextextended(%s, 0))", [f"styles:{kind}"])

    def find_by_name(self, kind: str, name: str, exclude_id: UUID | None = None) -> Row | None:
        return self.one(
            """select id, name from public.filters
               where kind = %s and lower(btrim(name)) = lower(btrim(%s)) and id is distinct from %s limit 1""",
            [kind, name, exclude_id],
        )

    def find_by_model_hash(self, sha256: str, exclude_id: UUID | None = None) -> Row | None:
        """The same GLB bytes, whatever its name or kind."""
        return self.one(
            """select id, name, kind from public.filters
               where provider = 'custom_3d' and model_sha256 = %s and id is distinct from %s limit 1""",
            [sha256, exclude_id],
        )

    def set_beard_style(self, filter_id: UUID, style: str | None) -> None:
        self.run("update public.filters set beard_style = %s where id = %s", [style, filter_id])

