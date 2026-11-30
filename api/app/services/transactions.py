"""History: the movements (entries) of one wallet, newest first, in pages."""

from uuid import UUID

from sqlalchemy import select
from sqlalchemy.orm import Session, aliased

from app.models import Account, Entry, PaymentRequest, Transaction, User
from app.schemas.wallet import TransactionOut, TransactionPage
from app.services.wallet import get_wallet


def list_transactions(
    db: Session, *, user_id: UUID, limit: int, before_entry_id: int | None
) -> TransactionPage:
    """One page of the user's movements, ordered by entries.id descending.

    The cursor is the entries.id of the last movement of the previous page. Entry ids only grow,
    so a movement made while the user is paging has a bigger id: it never appears in a later page
    and never pushes a row into the next page twice (no repeats, no gaps).

    Everything comes from ONE query, whatever the page size: the transaction, the other person's
    name and the charge's description are joined in, never fetched row by row.
    """
    wallet = get_wallet(db, user_id)

    other_entry = aliased(Entry)
    other_account = aliased(Account)
    # The other person's name: the user who owns the other side of the same transaction. A
    # correlated subquery (not a JOIN) so each entry stays exactly one row even if a future
    # transaction has more than two movements. For a top-up the other side is the system account,
    # which has no user, so the name is NULL.
    counterparty_name = (
        select(User.display_name)
        .join(other_account, other_account.user_id == User.id)
        .join(other_entry, other_entry.account_id == other_account.id)
        .where(
            other_entry.transaction_id == Entry.transaction_id,
            other_entry.account_id != Entry.account_id,
        )
        .order_by(other_entry.id)
        .limit(1)
        .correlate(Entry)
        .scalar_subquery()
    )

    query = (
        select(
            Entry.id.label("entry_id"),
            Entry.amount_cents,
            Transaction.id,
            Transaction.type,
            Transaction.created_at,
            PaymentRequest.description,
            counterparty_name.label("counterparty_name"),
        )
        .join(Transaction, Transaction.id == Entry.transaction_id)
        .outerjoin(PaymentRequest, PaymentRequest.id == Transaction.payment_request_id)
        .where(Entry.account_id == wallet.id)
        .order_by(Entry.id.desc())
        # One extra row tells us whether there is a next page without a COUNT query.
        .limit(limit + 1)
    )
    if before_entry_id is not None:
        query = query.where(Entry.id < before_entry_id)

    rows = db.execute(query).all()
    has_more = len(rows) > limit
    rows = rows[:limit]

    items = [
        TransactionOut(
            id=row.id,
            type=row.type,
            # The entry's sign says whether money entered or left THIS wallet.
            direction="in" if row.amount_cents > 0 else "out",
            amount_cents=abs(row.amount_cents),
            counterparty_name=row.counterparty_name,
            description=row.description,
            created_at=row.created_at,
        )
        for row in rows
    ]
    next_cursor = str(rows[-1].entry_id) if has_more else None
    return TransactionPage(items=items, next_cursor=next_cursor)
