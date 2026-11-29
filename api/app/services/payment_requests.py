"""QR charges: creating one and reading its current state.

Nothing here moves money, so creating a charge needs no Idempotency-Key and no locks.
"""

from dataclasses import dataclass
from datetime import timedelta
from uuid import UUID

from sqlalchemy import exists, func, select
from sqlalchemy.orm import Session

from app.core.errors import ApiError
from app.models import Account, PaymentRequest, Transaction, User
from app.services.wallet import get_wallet

LIFETIME = timedelta(minutes=10)
QR_PREFIX = "NSP:1:REQ:"  # app prefix, format version, type

PENDING = "pending"
PAID = "paid"
EXPIRED = "expired"


@dataclass(frozen=True)
class PaymentRequestView:
    """A charge plus the data that is not stored in its row."""

    payment_request: PaymentRequest
    payee_name: str
    currency: str
    status: str

    @property
    def qr_payload(self) -> str:
        return f"{QR_PREFIX}{self.payment_request.id}"


def create(
    db: Session, *, payee_id: UUID, amount_cents: int, description: str | None
) -> PaymentRequestView:
    payment_request = PaymentRequest(
        payee_account_id=get_wallet(db, payee_id).id,
        amount_cents=amount_cents,
        # An empty or blank description means "no description".
        description=(description or "").strip() or None,
        # Computed by PostgreSQL in the INSERT, with the same clock that decides expiration.
        expires_at=func.now() + LIFETIME,
    )
    db.add(payment_request)
    db.commit()
    return get(db, payment_request.id)


def get(db: Session, payment_request_id: UUID) -> PaymentRequestView:
    is_paid = exists().where(Transaction.payment_request_id == PaymentRequest.id)
    row = db.execute(
        select(
            PaymentRequest,
            User.display_name,
            Account.currency,
            is_paid.label("is_paid"),
            (PaymentRequest.expires_at <= func.now()).label("is_expired"),
        )
        .join(Account, Account.id == PaymentRequest.payee_account_id)
        .join(User, User.id == Account.user_id)
        .where(PaymentRequest.id == payment_request_id)
    ).one_or_none()
    if row is None:
        raise ApiError(404, "payment_request_not_found", "This payment request does not exist.")

    # Paid wins over expired: a charge paid in time stays paid forever.
    status = PAID if row.is_paid else EXPIRED if row.is_expired else PENDING
    return PaymentRequestView(row.PaymentRequest, row.display_name, row.currency, status)
