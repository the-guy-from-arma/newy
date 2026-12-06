from fastapi import APIRouter, Depends, HTTPException
from sqlalchemy import update
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session

from app.database import get_db
from app.models import User, UserPreference
from app.preferences import Preferences, read_preferences
from app.security import get_current_user
from app.routers.roster import refresh_future_assignments

router = APIRouter(prefix="/preferences", tags=["preferences"])


@router.get("", response_model=Preferences)
def get_preferences(db: Session = Depends(get_db), user: User = Depends(get_current_user)):
    return read_preferences(db, user.id)


@router.put("", response_model=Preferences)
def save_preferences(payload: Preferences, db: Session = Depends(get_db), user: User = Depends(get_current_user)):
    saved = payload.model_copy(update={"version": payload.version + 1})
    if payload.version == 0:
        db.add(UserPreference(user_id=user.id, version=1, payload=saved.model_dump(mode="json")))
        try:
            refresh_future_assignments(db, user.id)
            db.commit()
        except IntegrityError as exc:
            db.rollback()
            raise HTTPException(409, "Settings changed on another device. Reload before saving.") from exc
    else:
        result = db.execute(update(UserPreference).where(UserPreference.user_id == user.id, UserPreference.version == payload.version).values(version=saved.version, payload=saved.model_dump(mode="json")))
        if result.rowcount != 1:
            db.rollback()
            raise HTTPException(409, "Settings changed on another device. Reload before saving.")
        refresh_future_assignments(db, user.id)
        db.commit()
    return saved
