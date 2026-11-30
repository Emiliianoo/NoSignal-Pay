"""GET /transactions: the signed-in user's movements, newest first, with cursor pagination."""

from uuid import uuid4

import pytest
from fastapi.testclient import TestClient
from sqlalchemy import event

from app.db.session import engine

REGISTER = "/api/v1/auth/register"
TOP_UPS = "/api/v1/wallet/top-ups"
PAYMENT_REQUESTS = "/api/v1/payment-requests"
PAYMENTS = "/api/v1/payments"
TRANSACTIONS = "/api/v1/transactions"


# ---------- helpers ----------


def register(client: TestClient, email: str = "ana@example.com", name: str = "Ana") -> dict:
    body = {"email": email, "password": "correct-horse", "display_name": name}
    token = client.post(REGISTER, json=body).json()["access_token"]
    return {"Authorization": f"Bearer {token}"}


def top_up(client: TestClient, auth: dict, amount: int = 10_000) -> str:
    """Tops up and returns the transaction id."""
    headers = {**auth, "Idempotency-Key": f"top-{uuid4()}"}
    response = client.post(TOP_UPS, json={"amount_cents": amount}, headers=headers)
    assert response.status_code == 201
    return response.json()["transaction"]["id"]


def pay(client: TestClient, payer: dict, payee: dict, amount: int, description: str | None) -> str:
    """The payee creates a charge and the payer pays it. Returns the transaction id."""
    charge = client.post(
        PAYMENT_REQUESTS, json={"amount_cents": amount, "description": description}, headers=payee
    )
    assert charge.status_code == 201
    headers = {**payer, "Idempotency-Key": f"pay-{uuid4()}"}
    response = client.post(
        PAYMENTS, json={"payment_request_id": charge.json()["id"]}, headers=headers
    )
    assert response.status_code == 201
    return response.json()["transaction"]["id"]


def history(client: TestClient, auth: dict, **params) -> dict:
    response = client.get(TRANSACTIONS, params=params, headers=auth)
    assert response.status_code == 200, response.text
    return response.json()


def all_pages(client: TestClient, auth: dict, limit: int) -> list[list[str]]:
    """Follows next_cursor until the end; returns the ids of each page."""
    pages, cursor = [], None
    while True:
        params = {"limit": limit} if cursor is None else {"limit": limit, "cursor": cursor}
        body = history(client, auth, **params)
        pages.append([item["id"] for item in body["items"]])
        cursor = body["next_cursor"]
        if cursor is None:
            return pages


def error_code(response) -> str:
    return response.json()["error"]["code"]


# ---------- content ----------


def test_new_user_has_no_movements(client: TestClient) -> None:
    body = history(client, register(client))

    assert body == {"items": [], "next_cursor": None}


def test_top_up_is_incoming_without_counterparty(client: TestClient) -> None:
    auth = register(client)
    transaction_id = top_up(client, auth, 50_000)

    [item] = history(client, auth)["items"]

    assert item["id"] == transaction_id
    assert item["type"] == "top_up"
    assert item["direction"] == "in"
    assert item["amount_cents"] == 50_000
    assert item["counterparty_name"] is None
    assert item["description"] is None
    assert item["created_at"]


def test_payment_is_seen_from_both_sides(client: TestClient) -> None:
    ana = register(client, "ana@example.com", "Ana")
    luis = register(client, "luis@example.com", "Luis")
    top_up(client, ana, 10_000)
    transaction_id = pay(client, payer=ana, payee=luis, amount=8_550, description="Café y pan")

    [paid, _top_up] = history(client, ana)["items"]
    [received] = history(client, luis)["items"]

    assert paid["id"] == received["id"] == transaction_id
    assert paid["type"] == received["type"] == "payment"
    # Same amount, always positive; direction carries the sign.
    assert paid["amount_cents"] == received["amount_cents"] == 8_550
    assert paid["direction"] == "out"
    assert received["direction"] == "in"
    # Each one sees the other person.
    assert paid["counterparty_name"] == "Luis"
    assert received["counterparty_name"] == "Ana"
    # The description comes from the charge.
    assert paid["description"] == received["description"] == "Café y pan"


def test_payment_without_description(client: TestClient) -> None:
    ana = register(client, "ana@example.com", "Ana")
    luis = register(client, "luis@example.com", "Luis")
    top_up(client, ana)
    pay(client, payer=ana, payee=luis, amount=100, description=None)

    [received] = history(client, luis)["items"]

    assert received["description"] is None
    assert received["counterparty_name"] == "Ana"


def test_newest_first(client: TestClient) -> None:
    auth = register(client)
    ids = [top_up(client, auth) for _ in range(3)]

    body = history(client, auth)

    assert [item["id"] for item in body["items"]] == ids[::-1]


# ---------- pagination ----------


def test_pages_have_no_repeats_and_no_gaps(client: TestClient) -> None:
    auth = register(client)
    ids = [top_up(client, auth) for _ in range(7)]

    pages = all_pages(client, auth, limit=3)

    assert [len(page) for page in pages] == [3, 3, 1]
    assert [i for page in pages for i in page] == ids[::-1]


def test_exactly_one_full_page_has_no_next_cursor(client: TestClient) -> None:
    auth = register(client)
    for _ in range(3):
        top_up(client, auth)

    body = history(client, auth, limit=3)

    assert len(body["items"]) == 3
    assert body["next_cursor"] is None


def test_next_cursor_is_text(client: TestClient) -> None:
    auth = register(client)
    for _ in range(2):
        top_up(client, auth)

    cursor = history(client, auth, limit=1)["next_cursor"]

    assert isinstance(cursor, str)
    assert cursor.isdigit()


def test_new_movement_between_pages_is_not_repeated_or_skipped(client: TestClient) -> None:
    auth = register(client)
    old_ids = [top_up(client, auth) for _ in range(4)]

    first = history(client, auth, limit=2)
    new_id = top_up(client, auth)  # arrives while the user is reading page 1
    second = history(client, auth, limit=2, cursor=first["next_cursor"])

    seen = [item["id"] for item in first["items"] + second["items"]]
    assert seen == old_ids[::-1]
    assert second["next_cursor"] is None
    # A fresh first page shows it on top.
    assert history(client, auth, limit=2)["items"][0]["id"] == new_id


def test_empty_cursor_means_first_page(client: TestClient) -> None:
    auth = register(client)
    transaction_id = top_up(client, auth)

    body = history(client, auth, cursor="")

    assert [item["id"] for item in body["items"]] == [transaction_id]


def test_one_query_per_page_whatever_its_size(client: TestClient) -> None:
    ana = register(client, "ana@example.com", "Ana")
    luis = register(client, "luis@example.com", "Luis")
    top_up(client, ana, 100_000)
    for _ in range(6):
        pay(client, payer=ana, payee=luis, amount=100, description="Taco")

    def statements_for(limit: int) -> int:
        statements = []

        def count(conn, cursor, statement, *args) -> None:
            statements.append(statement)

        event.listen(engine, "before_cursor_execute", count)
        try:
            history(client, ana, limit=limit)
        finally:
            event.remove(engine, "before_cursor_execute", count)
        return len(statements)

    # Bigger pages must not mean more queries (no query per row).
    small, big = statements_for(1), statements_for(7)
    assert small > 0
    assert small == big


# ---------- limit and cursor validation ----------


def test_default_limit_is_20(client: TestClient) -> None:
    auth = register(client)
    for _ in range(21):
        top_up(client, auth)

    body = history(client, auth)

    assert len(body["items"]) == 20
    assert body["next_cursor"] is not None


def test_limit_50_is_allowed(client: TestClient) -> None:
    auth = register(client)
    for _ in range(51):
        top_up(client, auth)

    body = history(client, auth, limit=50)

    assert len(body["items"]) == 50
    assert body["next_cursor"] is not None


@pytest.mark.parametrize("limit", ["0", "51", "-1", "abc", "1.5", ""])
def test_invalid_limit_is_422(client: TestClient, limit: str) -> None:
    response = client.get(TRANSACTIONS, params={"limit": limit}, headers=register(client))

    assert response.status_code == 422
    assert error_code(response) == "validation_error"


@pytest.mark.parametrize(
    "cursor",
    [
        "abc",
        "0",
        "-1",
        "1.5",
        "007",
        " 5",
        "9" * 19,  # would overflow a BIGINT; must be a 422, never a 500
        "99999999999999999999999999",
    ],
)
def test_invalid_cursor_is_422(client: TestClient, cursor: str) -> None:
    response = client.get(TRANSACTIONS, params={"cursor": cursor}, headers=register(client))

    assert response.status_code == 422
    assert error_code(response) == "validation_error"


def test_cursor_past_the_end_gives_an_empty_page(client: TestClient) -> None:
    auth = register(client)
    top_up(client, auth)

    body = history(client, auth, cursor="1")

    assert body == {"items": [], "next_cursor": None}


# ---------- authentication and privacy ----------


def test_requires_token(client: TestClient) -> None:
    response = client.get(TRANSACTIONS)

    assert response.status_code == 401
    assert error_code(response) == "not_authenticated"


def test_rejects_invalid_token(client: TestClient) -> None:
    response = client.get(TRANSACTIONS, headers={"Authorization": "Bearer not-a-token"})

    assert response.status_code == 401


def test_nobody_sees_other_peoples_movements(client: TestClient) -> None:
    ana = register(client, "ana@example.com", "Ana")
    luis = register(client, "luis@example.com", "Luis")
    eva = register(client, "eva@example.com", "Eva")
    ana_top_up = top_up(client, ana)
    luis_top_ups = [top_up(client, luis) for _ in range(3)]
    payment = pay(client, payer=ana, payee=luis, amount=500, description="Pan")

    ana_ids = {i for page in all_pages(client, ana, limit=1) for i in page}
    luis_ids = {i for page in all_pages(client, luis, limit=2) for i in page}

    assert ana_ids == {ana_top_up, payment}
    assert luis_ids == {*luis_top_ups, payment}
    # Eva took part in nothing, even when she pages with someone else's cursor.
    assert history(client, eva)["items"] == []
    assert history(client, eva, cursor="999")["items"] == []
