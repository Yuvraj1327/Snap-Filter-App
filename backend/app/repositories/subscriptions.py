from datetime import datetime
from typing import Any
from uuid import UUID

from app.repositories.base import Repository, Row, Where

PLAN_COLUMNS = """id, name, description, price_amount, currency_code, duration_days, android_product_id,
                  ios_product_id, sort_order, is_active, created_at, updated_at"""
PLAN_EDITABLE = frozenset(
    {
        "name",
        "description",
        "price_amount",
        "currency_code",
        "duration_days",
        "android_product_id",
        "ios_product_id",
        "sort_order",
    }
)

_VALID = "(s.status in ('active', 'cancelled') and s.starts_at <= now() and s.expires_at > now())"
SUBSCRIPTION_COLUMNS = f"""
    s.id, s.user_id, s.plan_id, p.name as plan_name, s.status, {_VALID} as is_valid,
    case when s.platform is null then 'manual' else 'store' end as source,
    s.platform, s.store_transaction_id, s.starts_at, s.expires_at, s.cancelled_at,
    s.created_at, s.updated_at, pr.email as user_email, pr.full_name as user_full_name
"""
_SUB_JOIN = """public.user_subscriptions s
    join public.subscription_plans p on p.id = s.plan_id
    join public.profiles pr on pr.id = s.user_id"""
SUBSCRIPTION_EDITABLE = frozenset({"status", "expires_at", "cancelled_at"})


class PlanRepository(Repository):
    def list_active(self, limit: int, offset: int) -> tuple[list[Row], int]:
        return self.page(PLAN_COLUMNS, "public.subscription_plans where is_active", [], "sort_order, name", limit, offset)

    def list_all(self, is_active: bool | None, limit: int, offset: int) -> tuple[list[Row], int]:
        w = Where()
        if is_active is not None:
            w.add("is_active = %s", is_active)
        return self.page(PLAN_COLUMNS, f"public.subscription_plans {w.sql}", w.params, "sort_order, name", limit, offset)

    def get(self, plan_id: UUID) -> Row | None:
        return self.one(f"select {PLAN_COLUMNS} from public.subscription_plans where id = %s", [plan_id])

    def get_by_product(self, platform: str, product_id: str) -> Row | None:
        column = "android_product_id" if platform == "android" else "ios_product_id"
        return self.one(
            f"select {PLAN_COLUMNS} from public.subscription_plans where {column} = %s and is_active", [product_id]
        )

    def name_taken(self, name: str, exclude_id: UUID | None = None) -> bool:
        return bool(
            self.scalar(
                "select exists (select 1 from public.subscription_plans where lower(name) = lower(%s) and id is distinct from %s)",
                [name, exclude_id],
            )
        )

    def create(self, v: dict[str, Any]) -> UUID:
        return self.scalar(
            """insert into public.subscription_plans
                 (name, description, price_amount, currency_code, duration_days, android_product_id, ios_product_id, sort_order)
               values (%(name)s, %(description)s, %(price_amount)s, %(currency_code)s, %(duration_days)s,
                       %(android_product_id)s, %(ios_product_id)s, %(sort_order)s)
               returning id""",
            v,
        )

    def update(self, plan_id: UUID, values: dict[str, Any]) -> None:
        self.update_by_id("subscription_plans", plan_id, values, PLAN_EDITABLE, "id")

    def set_active(self, plan_id: UUID, active: bool) -> None:
        self.run("update public.subscription_plans set is_active = %s where id = %s", [active, plan_id])


class SubscriptionRepository(Repository):
    # ---- customer (always scoped by user_id) ----
    def list_for_user(self, user_id: UUID, limit: int, offset: int) -> tuple[list[Row], int]:
        return self.page(
            SUBSCRIPTION_COLUMNS, f"{_SUB_JOIN} where s.user_id = %s", [user_id], "s.starts_at desc, s.id", limit, offset
        )

    def get_for_user(self, user_id: UUID, subscription_id: UUID) -> Row | None:
        return self.one(
            f"select {SUBSCRIPTION_COLUMNS} from {_SUB_JOIN} where s.user_id = %s and s.id = %s",
            [user_id, subscription_id],
        )

    def current_for_user(self, user_id: UUID) -> Row | None:
        return self.one(
            f"""select {SUBSCRIPTION_COLUMNS} from {_SUB_JOIN}
                where s.user_id = %s and {_VALID} order by s.expires_at desc limit 1""",
            [user_id],
        )

    # ---- admin ----
    def list_all(
        self,
        *,
        status: str | None,
        plan_id: UUID | None,
        user_id: UUID | None,
        only_valid: bool,
        limit: int,
        offset: int,
    ) -> tuple[list[Row], int]:
        w = Where()
        if status:
            w.add("s.status = %s", status)
        if plan_id:
            w.add("s.plan_id = %s", plan_id)
        if user_id:
            w.add("s.user_id = %s", user_id)
        if only_valid:
            w.add(_VALID)
        return self.page(
            SUBSCRIPTION_COLUMNS, f"{_SUB_JOIN} {w.sql}", w.params, "s.created_at desc, s.id", limit, offset
        )

    def get(self, subscription_id: UUID) -> Row | None:
        return self.one(f"select {SUBSCRIPTION_COLUMNS} from {_SUB_JOIN} where s.id = %s", [subscription_id])

    def create_manual(self, user_id: UUID, plan_id: UUID, starts_at: datetime, expires_at: datetime) -> UUID:
        # platform / store_transaction_id stay NULL: this is not a store purchase.
        return self.scalar(
            """insert into public.user_subscriptions (user_id, plan_id, status, starts_at, expires_at)
               values (%s, %s, 'active', %s, %s) returning id""",
            [user_id, plan_id, starts_at, expires_at],
        )

    def update(self, subscription_id: UUID, values: dict[str, Any]) -> None:
        self.update_by_id("user_subscriptions", subscription_id, values, SUBSCRIPTION_EDITABLE, "id")

    # ---- verified store purchases (written only after the store confirmed them) ----
    def find_store(self, platform: str, store_transaction_id: str) -> Row | None:
        return self.one(
            "select id, user_id from public.user_subscriptions where platform = %s and store_transaction_id = %s",
            [platform, store_transaction_id],
        )

    def create_store(
        self,
        user_id: UUID,
        plan_id: UUID,
        *,
        platform: str,
        store_transaction_id: str,
        status: str,
        starts_at: datetime,
        expires_at: datetime,
        cancelled_at: datetime | None,
    ) -> UUID:
        return self.scalar(
            """insert into public.user_subscriptions
                 (user_id, plan_id, status, platform, store_transaction_id, starts_at, expires_at, cancelled_at)
               values (%s, %s, %s, %s, %s, %s, %s, %s) returning id""",
            [user_id, plan_id, status, platform, store_transaction_id, starts_at, expires_at, cancelled_at],
        )

    def refresh_store(
        self,
        subscription_id: UUID,
        *,
        plan_id: UUID,
        status: str,
        starts_at: datetime,
        expires_at: datetime,
        cancelled_at: datetime | None,
    ) -> None:
        self.run(
            """update public.user_subscriptions
                  set plan_id = %s, status = %s, starts_at = %s, expires_at = %s, cancelled_at = %s
                where id = %s""",
            [plan_id, status, starts_at, expires_at, cancelled_at, subscription_id],
        )
