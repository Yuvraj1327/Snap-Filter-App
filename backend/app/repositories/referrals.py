from uuid import UUID

from app.repositories.base import Repository, Row, Where, like_pattern


class ReferralRepository(Repository):
    def count_made(self, referrer_id: UUID) -> int:
        return int(self.scalar("select count(*) from public.referrals where referrer_id = %s", [referrer_id]))

    def was_referred(self, user_id: UUID) -> bool:
        return bool(self.scalar("select exists (select 1 from public.referrals where referred_id = %s)", [user_id]))

    def list_made(self, referrer_id: UUID, limit: int, offset: int) -> tuple[list[Row], int]:
        return self.page(
            "id, created_at",
            "public.referrals where referrer_id = %s",
            [referrer_id],
            "created_at desc, id",
            limit,
            offset,
        )

    def create(self, referrer_id: UUID, referred_id: UUID, code: str) -> Row:
        return self.one(
            """insert into public.referrals (referrer_id, referred_id, referral_code_used)
               values (%s, %s, %s) returning id, referral_code_used, created_at""",
            [referrer_id, referred_id, code],
        )

    # ---- admin ----
    _ADMIN_COLUMNS = """r.id, r.referrer_id, a.email as referrer_email, a.full_name as referrer_name,
        r.referred_id, b.email as referred_email, b.full_name as referred_name,
        r.referral_code_used, r.created_at"""
    _ADMIN_FROM = """public.referrals r
        join public.profiles a on a.id = r.referrer_id
        join public.profiles b on b.id = r.referred_id"""

    def list_all(self, *, q: str | None, referrer_id: UUID | None, limit: int, offset: int) -> tuple[list[Row], int]:
        w = Where()
        if q:
            pattern = like_pattern(q)
            w.add(
                "(a.email ilike %s or b.email ilike %s or a.full_name ilike %s or b.full_name ilike %s "
                "or r.referral_code_used ilike %s)",
                pattern, pattern, pattern, pattern, pattern,
            )  # fmt: skip
        if referrer_id:
            w.add("r.referrer_id = %s", referrer_id)
        return self.page(
            self._ADMIN_COLUMNS, f"{self._ADMIN_FROM} {w.sql}", w.params, "r.created_at desc, r.id", limit, offset
        )

    def delete(self, referral_id: UUID) -> int:
        return self.run("delete from public.referrals where id = %s", [referral_id])

    def totals(self) -> Row:
        return self.one(
            """select count(*) as total,
                      count(*) filter (where created_at >= now() - interval '7 days') as last_7_days,
                      count(*) filter (where created_at >= now() - interval '30 days') as last_30_days,
                      count(distinct referrer_id) as unique_referrers
               from public.referrals"""
        )

    def user_count(self) -> int:
        return int(self.scalar("select count(*) from public.profiles"))

    def top_referrers(self, limit: int = 10) -> list[Row]:
        return self.all(
            """select p.id as user_id, p.email, p.full_name, count(*) as referrals
               from public.referrals r join public.profiles p on p.id = r.referrer_id
               group by p.id, p.email, p.full_name
               order by referrals desc, p.email limit %s""",
            [limit],
        )

    def series_last_30_days(self) -> list[Row]:
        return self.all(
            """select (created_at at time zone 'UTC')::date as day, count(*) as count
               from public.referrals where created_at >= now() - interval '30 days'
               group by 1 order by 1"""
        )
