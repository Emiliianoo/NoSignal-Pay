from uuid import UUID

from fastapi import APIRouter, Depends, status
from sqlalchemy.orm import Session

from app.core.deps import get_current_user
from app.db.session import get_db
from app.models import User
from app.schemas.payment import PaymentRequestCreate, PaymentRequestOut
from app.services import payment_requests
from app.services.payment_requests import PaymentRequestView

router = APIRouter(prefix="/payment-requests", tags=["payment-requests"])


@router.post("", response_model=PaymentRequestOut, status_code=status.HTTP_201_CREATED)
def create_payment_request(
    body: PaymentRequestCreate,
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> PaymentRequestOut:
    view = payment_requests.create(
        db,
        payee_id=current_user.id,
        amount_cents=body.amount_cents,
        description=body.description,
    )
    return _to_response(view)


# Any signed-in user who knows the id can read it: the payer needs the amount and the name before
# confirming. The id is random and only travels in the QR.
@router.get(
    "/{payment_request_id}",
    response_model=PaymentRequestOut,
    dependencies=[Depends(get_current_user)],
)
def read_payment_request(
    payment_request_id: UUID, db: Session = Depends(get_db)
) -> PaymentRequestOut:
    return _to_response(payment_requests.get(db, payment_request_id))


def _to_response(view: PaymentRequestView) -> PaymentRequestOut:
    payment_request = view.payment_request
    return PaymentRequestOut(
        id=payment_request.id,
        amount_cents=payment_request.amount_cents,
        currency=view.currency,
        description=payment_request.description,
        payee_name=view.payee_name,
        status=view.status,
        expires_at=payment_request.expires_at,
        created_at=payment_request.created_at,
        qr_payload=view.qr_payload,
    )
