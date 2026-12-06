"""Create the initial owner login once, without rotating existing credentials."""
from sqlalchemy import select
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session

from app.config import Settings
from app.models import User
from app.security import hash_password


def seed_owner(db: Session, config: Settings) -> None:
    if not config.owner_email or not config.owner_password:
        return
    email = str(config.owner_email).lower()
    if db.scalar(select(User.id).where(User.email == email)) is not None:
        return
    db.add(User(email=email, hashed_password=hash_password(config.owner_password.get_secret_value())))
    try:
        db.commit()
    except IntegrityError:
        db.rollback()
        # Another starting instance may have created the same owner.
        if db.scalar(select(User.id).where(User.email == email)) is None:
            raise
