"""Admin revenue schemas.

The system records NO payment amounts. A revenue figure is derived from what it does record: a subscription created from a
store purchase that Google Play / the App Store confirmed (`user_subscriptions.platform` is set), priced at its plan's reference
price (`subscription_plans.price_amount`). Every response says so (`amount_basis`) and which integrations would make the figures
exact (`missing_integrations`). Manual grants are never revenue.
"""

from datetime import date, datetime
from typing import Literal
from uuid import UUID

from pydantic import BaseModel, Field

from app.schemas.common import Platform, SubscriptionStatus

AmountBasis = Literal["plan_reference_price"]


class MoneyTotal(BaseModel):
    currency: str = Field(description="ISO 4217 code. Currencies are never added together.")
    amount: float
    transactions: int


class MonthlyRevenue(BaseModel):
    month: str = Field(description="YYYY-MM (UTC)")
    currency: str
    amount: float
    transactions: int


class YearlyRevenue(BaseModel):
    year: int
    currency: str
    amount: float
    transactions: int


class DailyRevenue(BaseModel):
    day: date
    currency: str
    amount: float
    transactions: int


class PlatformRevenue(BaseModel):
    platform: Platform
    currency: str
    amount: float
    transactions: int


class PlanRevenue(BaseModel):
    plan_id: UUID
    plan_name: str
    currency: str
    amount: float
    transactions: int


class MissingIntegration(BaseModel):
    code: str
    title: str
    detail: str


class MonetizationStatus(BaseModel):
    amount_basis: AmountBasis = "plan_reference_price"
    amounts_are_estimates: bool = True
    google_play_verification: bool = Field(description="Play Developer API credentials are configured on the backend")
    app_store_verification: bool = Field(description="App Store Server API credentials are configured on the backend")
    plans_total: int
    plans_active: int
    plans_with_store_product: int = Field(description="Plans that have a Google Play and/or App Store product id")
    store_transactions: int = Field(description="Subscriptions created from a store-verified purchase (all time)")
    manual_grants: int = Field(description="Subscriptions granted by an admin (all time); never counted as revenue")
    has_revenue_data: bool
    missing_integrations: list[MissingIntegration]


class RevenueOverview(BaseModel):
    date_from: date
    date_to: date
    generated_at: datetime
    monetization: MonetizationStatus
    all_time: list[MoneyTotal]
    this_month: list[MoneyTotal]
    this_year: list[MoneyTotal]
    selected_range: list[MoneyTotal]
    daily: list[DailyRevenue] = Field(description="Only days that have transactions, within the selected range")
    monthly: list[MonthlyRevenue] = Field(description="The last 12 calendar months that have transactions")
    yearly: list[YearlyRevenue]
    by_platform: list[PlatformRevenue] = Field(description="Selected range")
    by_plan: list[PlanRevenue] = Field(description="Selected range")
    manual_grants_in_range: int


class RevenueTransaction(BaseModel):
    id: UUID
    recorded_at: datetime = Field(description="When the backend first verified the purchase with the store")
    user_id: UUID
    user_email: str | None
    plan_id: UUID
    plan_name: str
    platform: Platform
    store_transaction_id: str
    status: SubscriptionStatus
    is_valid: bool
    starts_at: datetime
    expires_at: datetime
    amount: float = Field(description="The plan's reference price: not a settled payment")
    currency: str
    amount_basis: AmountBasis = "plan_reference_price"
