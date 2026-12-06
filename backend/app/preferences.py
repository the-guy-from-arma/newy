"""Account-wide planning rules, shared by every device and week."""
from typing import Literal
from pydantic import BaseModel, Field, field_validator
from sqlalchemy import select
from sqlalchemy.orm import Session

from app.models import UserPreference, PlannerWeek
from app.planning import WeekPlan, Availability


class Preferences(BaseModel):
    version: int = Field(default=0, ge=0)
    timezone: str = "America/New_York"
    max_shift_minutes: int = Field(default=240, ge=60, le=240)
    min_shift_gap_minutes: int = Field(default=120, ge=60, le=720)
    max_shifts_per_day: int = Field(default=1, ge=1, le=2)
    rush_preset: Literal["lunch", "dinner", "both", "munchies", "flexible"] = "both"
    humor_enabled: bool = True
    target_hours: int = Field(default=30, ge=1, le=60)
    availability: list[Availability] = Field(default_factory=lambda: [Availability(day=d) for d in range(5)], max_length=21)
    focus: Literal["balanced", "earnings", "project", "hours"] = "balanced"
    goal_title: str = Field(default="", max_length=160)
    earnings_target: float = Field(default=0, ge=0, le=1000000, allow_inf_nan=False)
    hourly_estimate: float = Field(default=25, ge=1, le=1000, allow_inf_nan=False)
    planning_notes: str = Field(default="", max_length=2000)
    accountability_account: str = Field(default="My separate account", min_length=1, max_length=80)
    mileage_mode: Literal["manual", "gps"] = "manual"
    theme_mode: Literal["system", "light", "dark"] = "system"

    # Reuse the same IANA zone validation as the weekly calendar.
    _zone = field_validator("timezone")(WeekPlan.valid_zone.__func__)


def read_preferences(db: Session, user_id: int) -> Preferences:
    row = db.scalar(select(UserPreference).where(UserPreference.user_id == user_id))
    if row:
        return Preferences.model_validate(row.payload)
    latest = db.scalar(select(PlannerWeek).where(PlannerWeek.user_id == user_id).order_by(PlannerWeek.week.desc()))
    if latest:
        return Preferences.model_validate({k: v for k, v in latest.payload.items() if k in ("timezone", "target_hours", "availability")})
    return Preferences()


def apply_preferences(db: Session, user_id: int, plan: WeekPlan) -> WeekPlan:
    row = db.scalar(select(UserPreference).where(UserPreference.user_id == user_id))
    if not row:
        return plan
    profile = Preferences.model_validate(row.payload)
    fields = ("timezone", "target_hours", "availability", "focus", "goal_title", "earnings_target", "hourly_estimate", "max_shift_minutes", "min_shift_gap_minutes", "max_shifts_per_day", "rush_preset", "humor_enabled")
    return WeekPlan.model_validate({**plan.model_dump(), **{name: getattr(profile, name) for name in fields}})
