"""Shared repository helpers.

Repositories contain SQL only (no business rules, no HTTP). All values reach the
database as bound parameters; the only strings interpolated into SQL are column
and table names that come from code constants, never from requests.
"""

from collections.abc import Mapping, Sequence
from typing import Any

from psycopg import Connection

Row = dict[str, Any]


def like_pattern(text: str) -> str:
    """Contains-match pattern with LIKE wildcards in `text` escaped."""
    escaped = text.replace("\\", "\\\\").replace("%", "\\%").replace("_", "\\_")
    return f"%{escaped}%"


class Where:
    """Small builder for optional WHERE conditions."""

    def __init__(self) -> None:
        self._clauses: list[str] = []
        self.params: list[Any] = []

    def add(self, clause: str, *params: Any) -> "Where":
        self._clauses.append(clause)
        self.params.extend(params)
        return self

    @property
    def sql(self) -> str:
        return f"where {' and '.join(self._clauses)}" if self._clauses else ""


class Repository:
    def __init__(self, conn: Connection[Row]) -> None:
        self.conn = conn

    def all(self, sql: str, params: Sequence[Any] | None = None) -> list[Row]:
        return self.conn.execute(sql, params).fetchall()

    def one(self, sql: str, params: Sequence[Any] | None = None) -> Row | None:
        return self.conn.execute(sql, params).fetchone()

    def run(self, sql: str, params: Sequence[Any] | None = None) -> int:
        return self.conn.execute(sql, params).rowcount

    def scalar(self, sql: str, params: Sequence[Any] | None = None) -> Any:
        row = self.conn.execute(sql, params).fetchone()
        return next(iter(row.values())) if row else None

    def page(
        self,
        columns: str,
        from_sql: str,
        params: Sequence[Any],
        order_by: str,
        limit: int,
        offset: int,
    ) -> tuple[list[Row], int]:
        total = self.scalar(f"select count(*) from {from_sql}", params)
        rows = self.all(
            f"select {columns} from {from_sql} order by {order_by} limit %s offset %s",
            [*params, limit, offset],
        )
        return rows, int(total or 0)

    def update_by_id(
        self,
        table: str,
        row_id: Any,
        values: Mapping[str, Any],
        allowed: frozenset[str],
        returning: str = "*",
    ) -> Row | None:
        columns = [c for c in values if c in allowed]
        if not columns:
            raise ValueError("no updatable columns supplied")
        assignments = ", ".join(f"{c} = %s" for c in columns)
        return self.one(
            f"update public.{table} set {assignments} where id = %s returning {returning}",
            [*(values[c] for c in columns), row_id],
        )
