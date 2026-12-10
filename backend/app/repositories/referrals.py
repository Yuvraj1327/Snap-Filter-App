from uuid import UUID

from app.repositories.base import Repository, Row


class ReferralRepository(Repository):
    def count_made(self, referrer_id: UUID) -> int:
        return int(self.scalar("select count(*) from public.referrals where referrer_id = %s", [referrer_id]))

    def was_referred(self, user_id: UUID) -> bool:
        return bool(self.scalar("select exists (select 1 from public.referrals where referred_id = %s)", [user_id]))

    def list_made(self, referrer_id: UUID, limit: int, offset: int) -> tuple[list[Row], int]:
        return self.page(
            "id, created_at", "public.referrals where referrer_id = %s", [referrer_id], "created_at desc, id", limit, offset
        )

    def create(self, referrer_id: UUID, referred_id: UUID, code: str) -> Row:
        return self.one(
            """insert into public.referrals (referrer_id, referred_id, referral_code_used)
               values (%s, %s, %s) returning id, referral_code_used, created_at""",
            [referrer_id, referred_id, code],
        )
