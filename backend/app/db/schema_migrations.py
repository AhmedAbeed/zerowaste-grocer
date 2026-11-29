"""
app/db/schema_migrations.py
Idempotent SQLite schema upgrades so existing databases gain new columns/tables
without requiring destructive drop_all.
"""
from sqlalchemy import text
from sqlalchemy.engine import Engine

from app.db.base import Base


def ensure_group4_schema(target_engine: Engine) -> None:
    """Creates any missing tables and adds Product.is_active if absent."""
    Base.metadata.create_all(bind=target_engine)
    with target_engine.begin() as conn:
        cols = [
            row[1]
            for row in conn.execute(text("PRAGMA table_info(products)")).fetchall()
        ]
        if cols and "is_active" not in cols:
            conn.execute(
                text(
                    "ALTER TABLE products ADD COLUMN is_active BOOLEAN NOT NULL DEFAULT 1"
                )
            )
