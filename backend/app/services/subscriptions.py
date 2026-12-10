"""Subscription plans, a user's subscriptions, and admin management.

A subscription is only ever created from (a) a purchase confirmed by the store through a
`PurchaseVerifier` (501 while that store's credentials are not configured), or (b) an
explicit manual grant by an admin, which is stored WITHOUT store details and is
reported as source="manual". Nothing is marked paid on a client's say-so.
"""

from datetime import datetime, timedelta, timezone
from uuid import UUID

import psycopg
from psycopg import Connection

from app.core.exceptions import ConflictError, NotFoundError, UnprocessableError
from app.integrations.purchases import PurchaseVerifier
from app.models.user import CurrentUser
from app.repositories.base import Row
from app.repositories.profiles import ProfileRepository
from app.repositories.subscriptions import PlanRepository, SubscriptionRepository
from app.schemas.common import Page
from app.schemas.subscriptions import (
    AdminPlanOut,
    AdminSubscriptionOut,
    PlanCreate,
    PlanOut,
    PlanUpdate,
    SubscriptionAdminUpdate,
    SubscriptionGrant,
    SubscriptionOut,
    SubscriptionStatusOut,
    VerifyPurchaseRequest,
)
from app.utils.pagination import PageParams


class SubscriptionService:
    def __init__(self, conn: Connection[Row], purchase_verifier: PurchaseVerifier) -> None:
        self.plans = PlanRepository(conn)
        self.subs = SubscriptionRepository(conn)
        self.profiles = ProfileRepository(conn)
        self.verifier = purchase_verifier

    # ================= customer =================
    def list_plans(self, page: PageParams) -> Page[PlanOut]:
        rows, total = self.plans.list_active(page.page_size, page.offset)
        return Page(items=[PlanOut(**r) for r in rows], total=total, page=page.page, page_size=page.page_size)

    def my_status(self, user: CurrentUser) -> SubscriptionStatusOut:
        row = self.subs.current_for_user(user.id)
        return SubscriptionStatusOut(
            is_subscribed=row is not None, subscription=SubscriptionOut(**row) if row else None
        )

    def my_history(self, user: CurrentUser, page: PageParams) -> Page[SubscriptionOut]:
        rows, total = self.subs.list_for_user(user.id, page.page_size, page.offset)
        return Page(items=[SubscriptionOut(**r) for r in rows], total=total, page=page.page, page_size=page.page_size)

    def my_subscription(self, user: CurrentUser, subscription_id: UUID) -> SubscriptionOut:
        row = self.subs.get_for_user(user.id, subscription_id)
        if row is None:
            raise NotFoundError("Subscription not found.", code="subscription_not_found")
        return SubscriptionOut(**row)

    def verify_purchase(self, user: CurrentUser, body: VerifyPurchaseRequest) -> SubscriptionOut:
        """Ask the store what this purchase really is, then record exactly that.

        The subscription's plan, status and validity window come from the store's
        reply; the client's word is only used to know which purchase to look up.
        Repeating the call (restore, renewal sync) refreshes the same row.
        """
        plan = self.plans.get_by_product(body.platform, body.product_id)
        if plan is None:
            raise UnprocessableError("This product is not sold as a subscription plan.", code="unknown_product")
        verified = self.verifier.verify(body.platform, body.product_id, body.purchase_token)

        # The store tags a purchase with the account that bought it; refuse another account's purchase.
        if verified.account_hint and verified.account_hint.lower() != str(user.id):
            raise ConflictError(
                "This purchase was made with a different account.", code="purchase_belongs_to_another_account"
            )

        existing = self.subs.find_store(verified.platform, verified.store_transaction_id)
        if existing is not None and existing["user_id"] != user.id:
            raise ConflictError(
                "This purchase is already linked to another account.", code="purchase_already_claimed"
            )
        fields = {
            "plan_id": plan["id"],
            "status": verified.state,
            "starts_at": verified.starts_at,
            "expires_at": verified.expires_at,
            "cancelled_at": verified.cancelled_at,
        }
        try:
            if existing is None:
                sub_id = self.subs.create_store(
                    user.id,
                    platform=verified.platform,
                    store_transaction_id=verified.store_transaction_id,
                    **fields,
                )
            else:
                sub_id = existing["id"]
                self.subs.refresh_store(sub_id, **fields)
        except psycopg.errors.UniqueViolation:
            # Lost a race with a concurrent verification of the same purchase.
            raise ConflictError("This purchase is already being processed.", code="purchase_already_claimed") from None
        row = self.subs.get_for_user(user.id, sub_id)
        assert row is not None
        return SubscriptionOut(**row)

    # ================= admin: plans =================
    def admin_list_plans(self, page: PageParams, is_active: bool | None) -> Page[AdminPlanOut]:
        rows, total = self.plans.list_all(is_active, page.page_size, page.offset)
        return Page(items=[AdminPlanOut(**r) for r in rows], total=total, page=page.page, page_size=page.page_size)

    def admin_get_plan(self, plan_id: UUID) -> AdminPlanOut:
        row = self.plans.get(plan_id)
        if row is None:
            raise NotFoundError("Plan not found.", code="plan_not_found")
        return AdminPlanOut(**row)

    def _check_product_ids(self, plan_id: UUID | None, values: dict) -> None:
        # Unique store product ids are enforced by the DB; give a clear error first.
        for field, label in (("android_product_id", "Android"), ("ios_product_id", "iOS")):
            value = values.get(field)
            if value and self.plans.one(
                f"select 1 from public.subscription_plans where {field} = %s and id is distinct from %s", [value, plan_id]
            ):
                raise ConflictError(f"Another plan already uses this {label} product id.", code="product_id_taken")

    def admin_create_plan(self, body: PlanCreate) -> AdminPlanOut:
        if self.plans.name_taken(body.name):
            raise ConflictError("A plan with this name already exists.", code="plan_name_taken")
        values = body.model_dump()
        self._check_product_ids(None, values)
        return self.admin_get_plan(self.plans.create(values))

    def admin_update_plan(self, plan_id: UUID, body: PlanUpdate) -> AdminPlanOut:
        self.admin_get_plan(plan_id)
        values = body.model_dump(exclude_unset=True)
        for required in ("name", "price_amount", "currency_code", "duration_days", "sort_order"):
            if required in values and values[required] is None:
                values.pop(required)
        if "name" in values and self.plans.name_taken(values["name"], exclude_id=plan_id):
            raise ConflictError("A plan with this name already exists.", code="plan_name_taken")
        self._check_product_ids(plan_id, values)
        if values:
            self.plans.update(plan_id, values)
        return self.admin_get_plan(plan_id)

    def admin_set_plan_active(self, plan_id: UUID, active: bool) -> AdminPlanOut:
        self.admin_get_plan(plan_id)
        self.plans.set_active(plan_id, active)
        return self.admin_get_plan(plan_id)

    # ================= admin: subscriptions =================
    def admin_list_subscriptions(
        self,
        page: PageParams,
        *,
        status: str | None,
        plan_id: UUID | None,
        user_id: UUID | None,
        only_valid: bool,
    ) -> Page[AdminSubscriptionOut]:
        rows, total = self.subs.list_all(
            status=status,
            plan_id=plan_id,
            user_id=user_id,
            only_valid=only_valid,
            limit=page.page_size,
            offset=page.offset,
        )
        return Page(
            items=[AdminSubscriptionOut(**r) for r in rows], total=total, page=page.page, page_size=page.page_size
        )

    def admin_get_subscription(self, subscription_id: UUID) -> AdminSubscriptionOut:
        row = self.subs.get(subscription_id)
        if row is None:
            raise NotFoundError("Subscription not found.", code="subscription_not_found")
        return AdminSubscriptionOut(**row)

    def admin_grant(self, body: SubscriptionGrant) -> AdminSubscriptionOut:
        if self.profiles.get(body.user_id) is None:
            raise NotFoundError("User not found.", code="user_not_found")
        plan = self.plans.get(body.plan_id)
        if plan is None:
            raise NotFoundError("Plan not found.", code="plan_not_found")
        starts = body.starts_at or datetime.now(timezone.utc)
        expires = body.expires_at or starts + timedelta(days=plan["duration_days"])
        if expires <= starts:
            raise UnprocessableError("expires_at must be after starts_at.", code="invalid_validity_window")
        return self.admin_get_subscription(self.subs.create_manual(body.user_id, body.plan_id, starts, expires))

    def admin_update_subscription(self, subscription_id: UUID, body: SubscriptionAdminUpdate) -> AdminSubscriptionOut:
        current = self.admin_get_subscription(subscription_id)
        values = {k: v for k, v in body.model_dump(exclude_unset=True).items() if v is not None}
        if current.source == "store" and (set(values) - {"status", "cancelled_at"} or values.get("status", "cancelled") != "cancelled"):
            # A store subscription's validity comes from the verified purchase. Admins may end
            # it, but never reactivate or extend it (that would override the store's verdict).
            raise UnprocessableError(
                "Store purchases can only be cancelled by an admin; their validity comes from the store.",
                code="store_subscription_locked",
            )
        if values.get("status") == "cancelled" and "cancelled_at" not in values and current.cancelled_at is None:
            values["cancelled_at"] = datetime.now(timezone.utc)
        new_expires = values.get("expires_at", current.expires_at)
        if new_expires <= current.starts_at:
            raise UnprocessableError("expires_at must be after starts_at.", code="invalid_validity_window")
        if values:
            self.subs.update(subscription_id, values)
        return self.admin_get_subscription(subscription_id)
