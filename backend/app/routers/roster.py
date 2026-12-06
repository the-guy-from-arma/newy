"""A daily assigned roster; attendance is personal accountability, never banking."""
from datetime import date, datetime, time, timedelta, timezone
from typing import Literal
from uuid import uuid4
from zoneinfo import ZoneInfo

from fastapi import APIRouter, Depends, HTTPException
from pydantic import BaseModel, Field
from sqlalchemy import select, update
from sqlalchemy.dialects.postgresql import insert as pg_insert
from sqlalchemy.dialects.sqlite import insert as sqlite_insert
from sqlalchemy.orm import Session

from app.database import get_db
from app.models import PlannerWeek, RosterShift, Shift, User
from app.planning import WeekPlan, windows, rush_windows, sessions
from app.preferences import apply_preferences, read_preferences
from app.security import get_current_user

router = APIRouter(prefix="/roster", tags=["roster"])


def now_utc():
    return datetime.now(timezone.utc)


def utc(value):
    return value.replace(tzinfo=timezone.utc) if value.tzinfo is None else value.astimezone(timezone.utc)


def reconcile(db, user_id, now):
    rows = db.scalars(select(RosterShift).where(RosterShift.user_id == user_id).with_for_update()).all()
    actual = db.scalars(select(Shift).where(Shift.user_id == user_id)).all()
    for row in rows:
        deadline = utc(row.starts_at) + timedelta(hours=2)
        present = next((s for s in actual if utc(s.started_at) <= min(deadline, now) and
                        utc(s.started_at) < utc(row.ends_at) and
                        (s.ended_at is None or utc(s.ended_at) > utc(row.starts_at)) and
                        utc(s.started_at) >= utc(row.starts_at) - timedelta(hours=1)), None)
        if row.status in ("assigned", "no_show") and present:
            was_missed = row.status == "no_show"
            row.status = "attended"
            row.checked_in_at = utc(present.started_at)
            if was_missed:
                row.excused_at = now
                row.note = "Attendance corrected from a logged shift; transfer history retained."
            row.version += 1
        elif row.status == "assigned" and now >= deadline:
            row.status = "no_show"
            row.no_show_at = deadline
            row.version += 1
    db.flush()
    return rows


def serialize(row):
    owed = row.status == "no_show" and row.transfer_paid_at is None
    zone = ZoneInfo(row.timezone)
    return {"id": row.id, "day": row.day, "timezone": row.timezone,
            "start_label": utc(row.starts_at).astimezone(zone).strftime("%I:%M %p").lstrip("0"),
            "end_label": utc(row.ends_at).astimezone(zone).strftime("%I:%M %p").lstrip("0"),
            "starts_at": utc(row.starts_at), "ends_at": utc(row.ends_at),
            "status": row.status, "version": row.version, "note": row.note,
            "issued_at": utc(row.issued_at), "check_in_deadline": utc(row.starts_at) + timedelta(hours=2),
            "reviewed_at": row.reviewed_at,
            "checked_in_at": row.checked_in_at, "canceled_at": row.canceled_at,
            "no_show_at": row.no_show_at, "excused_at": row.excused_at,
            "transfer_paid_at": row.transfer_paid_at, "transfer_amount": 15 if row.no_show_at else 0,
            "transfer_owed": 15 if owed else 0}


def day_plan(db, user_id, day):
    monday = day - timedelta(days=day.weekday())
    saved = db.scalar(select(PlannerWeek).where(PlannerWeek.user_id == user_id, PlannerWeek.week == monday))
    return monday, apply_preferences(db, user_id, WeekPlan.model_validate(saved.payload) if saved else WeekPlan())


def assignment_for_day(db, user_id, day, now):
    monday, plan = day_plan(db, user_id, day)
    tz = ZoneInfo(plan.timezone)
    available = [(a.astimezone(timezone.utc), z.astimezone(timezone.utc)) for a, z in windows(monday, plan) if a.date() == day]
    if not available:
        return None, "Unavailable · protected day"
    # Respect an existing calendar session, including its internal recovery breaks.
    for group in sessions(plan, plan.blocks):
        a, z = utc(group[0].start), utc(group[-1].end)
        if a.astimezone(tz).date() == day and a > now and z - a <= timedelta(minutes=plan.max_shift_minutes) and any(left <= a and z <= right for left, right in available):
            return (a, z, plan.timezone, "Assigned from your saved calendar"), None
    occupied = [(utc(b.start), utc(b.end)) for b in plan.blocks]
    gap = timedelta(minutes=plan.min_shift_gap_minutes)
    neighboring = db.scalars(select(RosterShift).where(
        RosterShift.user_id == user_id, RosterShift.day != day,
        RosterShift.status.in_(["assigned", "attended"]),
        RosterShift.starts_at < max(z for _, z in available) + gap,
        RosterShift.ends_at > min(a for a, _ in available) - gap)).all()
    occupied.extend((utc(row.starts_at) - gap, utc(row.ends_at) + gap) for row in neighboring)
    def free(intervals):
        result = []
        for a, z in intervals:
            if a <= now:
                continue  # No backdated obligations or surprise late starts.
            parts = [(a, z)]
            for left, right in occupied:
                parts = [(x, y) for p, q in parts for x, y in
                         ((p, min(q, left)), (max(p, right), q)) if x < y] if any(p < right and left < q for p, q in parts) else parts
            result.extend((p, min(q, p + timedelta(minutes=plan.max_shift_minutes))) for p, q in parts if q - p >= timedelta(minutes=30))
        return result
    preferred = [(a, z) for a, z in rush_windows(monday, plan) if a.astimezone(tz).date() == day]
    candidates = free(preferred)
    note = "Rush-hour assignment · recovery breaks included"
    if not candidates:
        candidates = free(available)
        note = "Assigned within availability; preferred rush did not fit"
    if not candidates:
        return None, "No free future window · check events or availability"
    a, z = max(candidates, key=lambda pair: ((pair[1] - pair[0]).total_seconds(), -pair[0].timestamp()))
    return (a, z, plan.timezone, note), None


def refresh_future_row(db, user_id, row, candidate, now):
    """Settings/events may change future assignments, never past attendance."""
    if row and row.status == "assigned" and utc(row.starts_at) > now:
        monday, plan = day_plan(db, user_id, row.day)
        if not any(a <= utc(row.starts_at) and utc(row.ends_at) <= z for a, z in windows(monday, plan)) or utc(row.ends_at) - utc(row.starts_at) > timedelta(minutes=plan.max_shift_minutes) or any(b.kind == "event" and b.start < utc(row.ends_at) and utc(row.starts_at) < b.end for b in plan.blocks):
            if candidate:
                row.starts_at, row.ends_at, row.timezone, _ = candidate
                row.issued_at, row.reviewed_at = now, None
                row.note = "Reassigned after availability, calendar or shift-limit changes"
            else:
                row.status, row.canceled_at, row.note = "canceled", now, "Released after availability, calendar or shift-limit changes"
            row.version += 1
    elif row and row.status == "canceled" and row.note.startswith("Released after") and candidate:
        row.starts_at, row.ends_at, row.timezone, _ = candidate
        row.status, row.canceled_at, row.reviewed_at, row.issued_at = "assigned", None, None, now
        row.note = "Reassigned after availability reopened"
        row.version += 1


def refresh_future_assignments(db, user_id, now=None):
    now = now or now_utc()
    db.flush()
    rows = db.scalars(select(RosterShift).where(RosterShift.user_id == user_id, RosterShift.starts_at > now).with_for_update()).all()
    for row in rows:
        candidate, _ = assignment_for_day(db, user_id, row.day, now)
        refresh_future_row(db, user_id, row, candidate, now)
    db.flush()


@router.get("")
def read_roster(start: date | None = None, db: Session = Depends(get_db), user: User = Depends(get_current_user)):
    now = now_utc()
    profile = read_preferences(db, user.id)
    today = now.astimezone(ZoneInfo(profile.timezone)).date()
    first = start or today - timedelta(days=today.weekday())
    if first.weekday() != 0 or abs((first - today).days) > 370:
        raise HTTPException(422, "Choose a Monday within a year of today")
    reconcile(db, user.id, now)
    days = []
    for offset in range(14):
        day = first + timedelta(days=offset)
        row = db.scalar(select(RosterShift).where(RosterShift.user_id == user.id, RosterShift.day == day))
        candidate, reason = assignment_for_day(db, user.id, day, now) if day >= today else (None, "No issued shift")
        refresh_future_row(db, user.id, row, candidate, now)
        if row is None and candidate:
            a, z, zone, note = candidate
            values = dict(id=uuid4().hex, user_id=user.id, day=day, timezone=zone, starts_at=a, ends_at=z,
                          status="assigned", issued_at=now, note=note, version=1)
            insert = pg_insert if db.bind.dialect.name == "postgresql" else sqlite_insert
            db.execute(insert(RosterShift).values(**values).on_conflict_do_nothing(index_elements=["user_id", "day"]))
            row = db.scalar(select(RosterShift).where(RosterShift.user_id == user.id, RosterShift.day == day))
        days.append({"day": day, "shift": serialize(row) if row else None, "reason": reason if row is None else None})
    db.commit()
    rows = db.scalars(select(RosterShift).where(RosterShift.user_id == user.id, RosterShift.no_show_at.is_not(None))).all()
    return {"days": days, "timezone": profile.timezone, "target_hours": profile.target_hours,
            "humor_enabled": profile.humor_enabled,
            "accountability_account": profile.accountability_account,
            "ledger": [serialize(row) for row in rows],
            "transfer_owed": sum(serialize(row)["transfer_owed"] for row in rows),
            "rule": "Uncanceled and absent two hours after start: $15 owed to your separate account. Transfers are manual."}


class Action(BaseModel):
    action: Literal["keep", "restore", "check_in", "cancel", "paid", "excuse"]
    version: int = Field(ge=1)
    note: str = Field(default="", max_length=500)


@router.post("/{shift_id}/action")
def act(shift_id: str, payload: Action, db: Session = Depends(get_db), user: User = Depends(get_current_user)):
    now = now_utc()
    reconcile(db, user.id, now)
    # Persist deadline transitions even if the requested late action is rejected.
    db.commit()
    row = db.scalar(select(RosterShift).where(RosterShift.id == shift_id, RosterShift.user_id == user.id))
    if row is None:
        raise HTTPException(404, "Assigned shift not found")
    if row.version != payload.version:
        raise HTTPException(409, "Attendance changed. Refresh the roster before trying again.")
    changes = {"version": row.version + 1}
    if payload.action == "keep":
        if row.status != "assigned" or utc(row.starts_at) <= now:
            raise HTTPException(409, "Only future assigned days can be reviewed")
        changes.update(reviewed_at=now)
    elif payload.action == "restore":
        monday, plan = day_plan(db, user.id, row.day)
        if row.status != "canceled" or utc(row.starts_at) <= now or not any(a <= utc(row.starts_at) and utc(row.ends_at) <= z for a, z in windows(monday, plan)) or utc(row.ends_at) - utc(row.starts_at) > timedelta(minutes=plan.max_shift_minutes):
            raise HTTPException(422, "Only a future canceled shift that fits your current availability and shift limit can be restored")
        if any(b.kind == "event" and b.start < utc(row.ends_at) and utc(row.starts_at) < b.end for b in plan.blocks):
            raise HTTPException(422, "A saved event conflicts with this shift")
        changes.update(status="assigned", canceled_at=None, reviewed_at=None, note="Restored to your assigned roster")
    elif payload.action == "check_in":
        if row.status != "assigned" or not utc(row.starts_at) - timedelta(hours=1) <= now < utc(row.starts_at) + timedelta(hours=2):
            raise HTTPException(409, "Check in from one hour before start until the two-hour deadline. Correct a past attendance mark with a note.")
        changes.update(status="attended", checked_in_at=now)
    elif payload.action == "cancel":
        if row.status != "assigned":
            raise HTTPException(409, "This shift is no longer assigned. A past no-show needs an attendance correction.")
        changes.update(status="canceled", canceled_at=now, note=payload.note or "Canceled before the no-show deadline")
    elif payload.action == "paid":
        if row.status != "no_show":
            raise HTTPException(409, "Only a no-show transfer can be marked paid")
        if row.transfer_paid_at is not None:
            return serialize(row)
        changes.update(transfer_paid_at=now)
    elif payload.action == "excuse":
        if row.status != "no_show" or len(payload.note.strip()) < 3:
            raise HTTPException(422, "An attendance correction needs a no-show and a reason")
        changes.update(status="excused", excused_at=now, note=payload.note.strip())
    result = db.execute(update(RosterShift).where(RosterShift.id == row.id, RosterShift.version == row.version).values(**changes))
    if result.rowcount != 1:
        db.rollback()
        raise HTTPException(409, "Attendance changed. Refresh the roster.")
    db.commit()
    db.refresh(row)
    return serialize(row)
