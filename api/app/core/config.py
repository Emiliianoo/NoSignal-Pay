from pydantic import Field, field_validator
from pydantic_settings import BaseSettings


class Settings(BaseSettings):
    """App settings read from environment variables (see .env.example)."""

    database_url: str  # DATABASE_URL
    jwt_secret: str = Field(min_length=32)  # JWT_SECRET: at least 32 random bytes
    jwt_expires_seconds: int = 24 * 60 * 60  # JWT_EXPIRES_SECONDS: 24 hours by default

    @field_validator("database_url")
    @classmethod
    def use_psycopg_driver(cls, url: str) -> str:
        """Hosts like Render give postgresql:// (or postgres://), which SQLAlchemy would open with
        psycopg2. We install psycopg 3, so the driver has to be named in the URL."""
        for prefix in ("postgresql://", "postgres://"):
            if url.startswith(prefix):
                return "postgresql+psycopg://" + url.removeprefix(prefix)
        return url


settings = Settings()
