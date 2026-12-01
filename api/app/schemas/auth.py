from datetime import datetime
from typing import Annotated, Literal
from uuid import UUID

from pydantic import EmailStr, Field, StringConstraints

from app.schemas.common import NO_NULL_CHARACTER, RequestModel, ResponseModel


class RegisterRequest(RequestModel):
    email: EmailStr
    password: str = Field(min_length=8, max_length=128)
    # Spaces around the name are removed first, so a blank name does not count as 1 character.
    display_name: Annotated[
        str,
        StringConstraints(
            strip_whitespace=True, min_length=1, max_length=50, pattern=NO_NULL_CHARACTER
        ),
    ]


class LoginRequest(RequestModel):
    email: EmailStr
    password: str = Field(min_length=1, max_length=128)


class UserOut(ResponseModel):
    id: UUID
    email: EmailStr
    display_name: str
    created_at: datetime


class AuthResponse(ResponseModel):
    access_token: str
    token_type: Literal["bearer"] = "bearer"
    expires_in: int  # seconds
    user: UserOut
