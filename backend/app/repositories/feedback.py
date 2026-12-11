from uuid import UUID

from app.repositories.base import Repository, Row, Where, like_pattern

_COLUMNS = """f.id, f.user_id, coalesce(p.email, f.contact_email) as user_email, p.full_name as user_name,
    f.type, f.subject, f.message, f.status, f.admin_note, f.platform, f.app_version,
    f.resolved_at, f.created_at, f.updated_at"""
_FROM = "public.feedback f left join public.profiles p on p.id = f.user_id"


class FeedbackRepository(Repository):
    def create(self, user_id: UUID, email: str | None, values: dict) -> Row:
        return self.one(
            """insert into public.feedback (user_id, contact_email, type, subject, message, platform, app_version)
               values (%s, %s, %s, %s, %s, %s, %s) returning id, status, created_at""",
            [user_id, email, values["type"], values.get("subject"), values["message"],
             values.get("platform"), values.get("app_version")],
        )  # fmt: skip

    def clear_contact_email(self, user_id: UUID) -> int:
        """Account deletion: the entries stay (anonymised) but no longer carry the person's email."""
        return self.run("update public.feedback set contact_email = null where user_id = %s", [user_id])

    def count_recent(self, user_id: UUID, hours: int = 1) -> int:
        return int(
            self.scalar(
                "select count(*) from public.feedback where user_id = %s and created_at >= now() - make_interval(hours => %s)",
                [user_id, hours],
            )
        )

    def list(self, *, status: str | None, type_: str | None, q: str | None, limit: int, offset: int):
        w = Where()
        if status:
            w.add("f.status = %s", status)
        if type_:
            w.add("f.type = %s", type_)
        if q:
            pattern = like_pattern(q)
            w.add(
                "(f.subject ilike %s or f.message ilike %s or p.email ilike %s or f.contact_email ilike %s)",
                pattern, pattern, pattern, pattern,
            )  # fmt: skip
        return self.page(_COLUMNS, f"{_FROM} {w.sql}", w.params, "f.created_at desc, f.id", limit, offset)

    def get(self, feedback_id: UUID) -> Row | None:
        return self.one(f"select {_COLUMNS} from {_FROM} where f.id = %s", [feedback_id])

    def update(self, feedback_id: UUID, values: dict) -> None:
        sets, params = [], []
        if "status" in values:
            sets += [
                "status = %s",
                "resolved_at = case when %s in ('resolved', 'closed') then coalesce(resolved_at, now()) else null end",
            ]
            params += [values["status"], values["status"]]
        if "admin_note" in values:
            sets.append("admin_note = %s")
            params.append(values["admin_note"])
        if sets:
            self.run(f"update public.feedback set {', '.join(sets)} where id = %s", [*params, feedback_id])

    def delete(self, feedback_id: UUID) -> int:
        return self.run("delete from public.feedback where id = %s", [feedback_id])

    def summary(self) -> Row:
        return self.one(
            """select count(*) as total,
                      count(*) filter (where status = 'open') as open,
                      count(*) filter (where status = 'in_progress') as in_progress,
                      count(*) filter (where status = 'resolved') as resolved,
                      count(*) filter (where status = 'closed') as closed
               from public.feedback"""
        )
