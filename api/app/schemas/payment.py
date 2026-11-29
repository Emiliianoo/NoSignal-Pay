from datetime import datetime
from typing import Literal
from uuid import UUID

from pydantic import Field

from app.schemas.common import NO_NULL_CHARACTER, AmountCents, RequestModel, ResponseModel


class PaymentRequestCreate(RequestModel):
    amount_cents: AmountCents
    description: str | None = Field(default=None, max_length=140, pattern=NO_NULL_CHARACTER)


class PaymentRequestOut(ResponseModel):
    id: UUID
    amount_cents: int
    currency: Literal["MXN"]
    description: str | None
    payee_name: str
    status: Literal["pending", "paid", "expired"]
    expires_at: datetime
    created_at: datetime
    qr_payload: str


class PaymentCreate(RequestModel):
    """Only the charge to pay. Never an amount: the server takes it from the payment request."""

    payment_request_id: UUID
