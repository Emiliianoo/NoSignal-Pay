from typing import Annotated

from fastapi import APIRouter, Depends, Query
from sqlalchemy.orm import Session

from app.core.deps import get_current_user
from app.db.session import get_db
from app.models import User
from app.schemas.wallet import TransactionPage
from app.services import transactions

router = APIRouter(prefix="/transactions", tags=["transactions"])

# An entries.id as text: digits only, no leading zero. At most 18 digits so it always fits in a
# PostgreSQL BIGINT; a bigger number would make the query fail with a 500 instead of a 422.
# An empty value ("?cursor=") means the first page, like leaving it out.
CURSOR_PATTERN = r"^([1-9][0-9]{0,17})?$"


@router.get("", response_model=TransactionPage)
def list_transactions(
    limit: Annotated[int, Query(ge=1, le=50)] = 20,
    cursor: Annotated[str | None, Query(pattern=CURSOR_PATTERN)] = None,
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> TransactionPage:
    return transactions.list_transactions(
        db,
        user_id=current_user.id,
        limit=limit,
        before_entry_id=int(cursor) if cursor else None,
    )
