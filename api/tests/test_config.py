import pytest

from app.core.config import Settings


@pytest.mark.parametrize(
    "url",
    [
        "postgresql://user:pass@host:5432/db",
        "postgres://user:pass@host:5432/db",
        "postgresql+psycopg://user:pass@host:5432/db",
    ],
)
def test_database_url_always_uses_psycopg_3(url: str) -> None:
    settings = Settings(database_url=url, jwt_secret="x" * 32)

    assert settings.database_url == "postgresql+psycopg://user:pass@host:5432/db"
