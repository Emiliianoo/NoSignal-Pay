"""POST /payment-requests and GET /payment-requests/{id}."""

from datetime import datetime, timedelta
from uuid import UUID, uuid4

import pytest
from fastapi.testclient import TestClient
from sqlalchemy import func, select
from sqlalchemy.orm import Session

from app.models import Entry, PaymentRequest, Transaction

REGISTER = "/api/v1/auth/register"
WALLET = "/api/v1/wallet"
TOP_UPS = "/api/v1/wallet/top-ups"
PAYMENTS = "/api/v1/payments"
PAYMENT_REQUESTS = "/api/v1/payment-requests"


# ---------- helpers ----------


def register(client: TestClient, email: str, name: str) -> dict[str, str]:
    body = {"email": email, "password": "correct-horse", "display_name": name}
    token = client.post(REGISTER, json=body).json()["access_token"]
    return {"Authorization": f"Bearer {token}"}


def charge(client: TestClient, auth: dict[str, str], **body):
    return client.post(PAYMENT_REQUESTS, json=body, headers=auth)


def read(client: TestClient, auth: dict[str, str], request_id):
    return client.get(f"{PAYMENT_REQUESTS}/{request_id}", headers=auth)


def fund(client: TestClient, auth: dict[str, str]) -> None:
    headers = {**auth, "Idempotency-Key": f"fund-{uuid4()}"}
    response = client.post(TOP_UPS, json={"amount_cents": 100_000}, headers=headers)
    assert response.status_code == 201


def pay(client: TestClient, auth: dict[str, str], request_id):
    headers = {**auth, "Idempotency-Key": f"pay-{uuid4()}"}
    return client.post(PAYMENTS, json={"payment_request_id": request_id}, headers=headers)


def make_old(db: Session, request_id: str) -> None:
    """Moves a charge 20 minutes into the past, so it expired 10 minutes ago.

    payment_requests is not part of the immutable ledger, so a test may UPDATE it.
    """
    payment_request = db.get(PaymentRequest, UUID(request_id))
    payment_request.created_at -= timedelta(minutes=20)
    payment_request.expires_at -= timedelta(minutes=20)
    db.commit()


def error_code(response) -> str:
    return response.json()["error"]["code"]


def count_requests(db: Session) -> int:
    db.expire_all()
    return db.scalar(select(func.count()).select_from(PaymentRequest))


@pytest.fixture
def luis(client: TestClient) -> dict[str, str]:
    """The payee."""
    return register(client, "luis@example.com", "Luis Méndez")


@pytest.fixture
def ana(client: TestClient) -> dict[str, str]:
    """The payer, with $1,000."""
    auth = register(client, "ana@example.com", "Ana Torres")
    fund(client, auth)
    return auth


# ---------- POST /payment-requests ----------


def test_create_returns_the_full_charge(client, luis) -> None:
    response = charge(client, luis, amount_cents=8_550, description="Café y pan")

    assert response.status_code == 201
    body = response.json()
    assert set(body) == {
        "id",
        "amount_cents",
        "currency",
        "description",
        "payee_name",
        "status",
        "expires_at",
        "created_at",
        "qr_payload",
    }
    assert body["amount_cents"] == 8_550
    assert body["currency"] == "MXN"
    assert body["description"] == "Café y pan"
    assert body["payee_name"] == "Luis Méndez"
    assert body["status"] == "pending"


def test_qr_payload_has_only_the_id(client, luis) -> None:
    body = charge(client, luis, amount_cents=8_550, description="Café").json()

    assert body["qr_payload"] == f"NSP:1:REQ:{body['id']}"
    assert UUID(body["id"]).version == 4


def test_charge_lasts_exactly_ten_minutes(client, luis) -> None:
    body = charge(client, luis, amount_cents=1_000).json()

    created_at = datetime.fromisoformat(body["created_at"])
    expires_at = datetime.fromisoformat(body["expires_at"])
    assert expires_at - created_at == timedelta(minutes=10)


def test_charge_belongs_to_the_caller_wallet(client, db, luis) -> None:
    body = charge(client, luis, amount_cents=1_000).json()

    wallet = client.get(WALLET, headers=luis).json()
    stored = db.get(PaymentRequest, UUID(body["id"]))
    assert str(stored.payee_account_id) == wallet["account_id"]


def test_creating_a_charge_moves_no_money(client, db, luis) -> None:
    charge(client, luis, amount_cents=1_000)

    assert db.scalar(select(func.count()).select_from(Transaction)) == 0
    assert db.scalar(select(func.count()).select_from(Entry)) == 0


@pytest.mark.parametrize("description", [None, "", "   "])
def test_blank_description_is_stored_as_none(client, luis, description) -> None:
    response = charge(client, luis, amount_cents=1_000, description=description)

    assert response.status_code == 201
    assert response.json()["description"] is None


def test_description_accepts_140_characters_but_not_141(client, db, luis) -> None:
    assert charge(client, luis, amount_cents=1, description="ñ" * 140).status_code == 201

    response = charge(client, luis, amount_cents=1, description="ñ" * 141)

    assert response.status_code == 422
    assert error_code(response) == "validation_error"
    assert count_requests(db) == 1


def test_description_rejects_the_null_character(client, db, luis) -> None:
    response = charge(client, luis, amount_cents=1_000, description="a\x00b")

    assert response.status_code == 422
    assert error_code(response) == "validation_error"
    assert count_requests(db) == 0


def test_description_accepts_several_lines(client, luis) -> None:
    response = charge(client, luis, amount_cents=1_000, description="Café\ny pan")

    assert response.status_code == 201
    assert response.json()["description"] == "Café\ny pan"


@pytest.mark.parametrize("amount", [1, 1_000_000])
def test_amount_limits_are_accepted(client, luis, amount) -> None:
    assert charge(client, luis, amount_cents=amount).status_code == 201


@pytest.mark.parametrize("amount", [100.0, "100", True, 0, -5, 1_000_001, None])
def test_invalid_amounts_are_rejected(client, db, luis, amount) -> None:
    response = charge(client, luis, amount_cents=amount)

    assert response.status_code == 422
    assert error_code(response) == "validation_error"
    assert count_requests(db) == 0


@pytest.mark.parametrize("field", ["payee_account_id", "expires_at", "status"])
def test_the_phone_cannot_choose_server_fields(client, db, luis, field) -> None:
    response = charge(client, luis, amount_cents=1_000, **{field: "anything"})

    assert response.status_code == 422
    assert error_code(response) == "validation_error"
    assert count_requests(db) == 0


def test_create_requires_token(client, db) -> None:
    response = charge(client, {}, amount_cents=1_000)

    assert response.status_code == 401
    assert error_code(response) == "not_authenticated"


# ---------- GET /payment-requests/{id} ----------


def test_payer_and_payee_read_the_same_charge(client, luis, ana) -> None:
    created = charge(client, luis, amount_cents=8_550, description="Café y pan").json()

    for reader in (luis, ana):
        response = read(client, reader, created["id"])
        assert response.status_code == 200
        assert response.json() == created


def test_unknown_charge_is_404(client, luis) -> None:
    response = read(client, luis, uuid4())

    assert response.status_code == 404
    assert error_code(response) == "payment_request_not_found"


def test_id_that_is_not_a_uuid_is_422(client, luis) -> None:
    response = read(client, luis, "not-a-uuid")

    assert response.status_code == 422
    assert error_code(response) == "validation_error"


def test_read_requires_token(client, luis) -> None:
    created = charge(client, luis, amount_cents=1_000).json()

    response = read(client, {}, created["id"])

    assert response.status_code == 401
    assert error_code(response) == "not_authenticated"


# ---------- status ----------


def test_status_is_expired_after_ten_minutes(client, db, luis) -> None:
    created = charge(client, luis, amount_cents=1_000).json()
    make_old(db, created["id"])

    assert read(client, luis, created["id"]).json()["status"] == "expired"


def test_paying_a_charge_changes_its_status_to_paid(client, luis, ana) -> None:
    """The whole online payment: charge, read, pay, and the payee sees it paid."""
    created = charge(client, luis, amount_cents=8_550, description="Café y pan").json()

    assert pay(client, ana, created["id"]).status_code == 201

    assert read(client, luis, created["id"]).json()["status"] == "paid"
    assert client.get(WALLET, headers=luis).json()["balance_cents"] == 8_550
    assert client.get(WALLET, headers=ana).json()["balance_cents"] == 91_450


def test_paid_charge_stays_paid_after_it_expires(client, db, luis, ana) -> None:
    created = charge(client, luis, amount_cents=1_000).json()
    pay(client, ana, created["id"])
    make_old(db, created["id"])

    assert read(client, luis, created["id"]).json()["status"] == "paid"


def test_a_failed_payment_leaves_the_charge_pending(client, luis, ana) -> None:
    created = charge(client, luis, amount_cents=100_001).json()

    assert error_code(pay(client, ana, created["id"])) == "insufficient_funds"

    assert read(client, luis, created["id"]).json()["status"] == "pending"


def test_another_paid_charge_does_not_affect_this_one(client, luis, ana) -> None:
    first = charge(client, luis, amount_cents=1_000).json()
    second = charge(client, luis, amount_cents=1_000).json()
    pay(client, ana, first["id"])

    assert read(client, luis, second["id"]).json()["status"] == "pending"
