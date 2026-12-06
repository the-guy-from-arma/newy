"""Validated weekly plans. AI suggestions never write to the calendar directly."""
from datetime import date, datetime, time, timedelta, timezone
from typing import Literal
from zoneinfo import ZoneInfo, ZoneInfoNotFoundError

from pydantic import BaseModel, Field, AwareDatetime, field_validator, model_validator


class Block(BaseModel):
    id: str = Field(min_length=1, max_length=80)
    title: str = Field(min_length=1, max_length=160)
    kind: Literal["event", "work", "break"] = "event"
    start: AwareDatetime
    end: AwareDatetime
    locked: bool = False
    notes: str = Field(default="", max_length=2000)

    @model_validator(mode="after")
    def ordered(self):
        if self.end <= self.start:
            raise ValueError("End must be after start")
        return self


class Idea(BaseModel):
    id: str = Field(min_length=1, max_length=80)
    title: str = Field(min_length=1, max_length=160)
    minutes: int = Field(default=60, ge=15, le=480)
    priority: Literal["high", "normal", "low"] = "normal"


class Availability(BaseModel):
    day: int = Field(ge=0, le=6)  # Monday = 0
    start_hour: int = Field(default=9, ge=0, le=23)
    end_hour: int = Field(default=18, ge=1, le=24)

    @model_validator(mode="after")
    def ordered(self):
        if self.end_hour <= self.start_hour:
            raise ValueError("Availability must end after it starts")
        return self


class WeekPlan(BaseModel):
    version: int = Field(default=0, ge=0)
    timezone: str = "America/New_York"
    max_shift_minutes: int = Field(default=240, ge=60, le=240)
    min_shift_gap_minutes: int = Field(default=120, ge=60, le=720)
    max_shifts_per_day: int = Field(default=1, ge=1, le=2)
    rush_preset: Literal["lunch", "dinner", "both", "munchies", "flexible"] = "both"
    humor_enabled: bool = True
    target_hours: int = Field(default=30, ge=1, le=60)
    focus: Literal["balanced", "earnings", "project", "hours"] = "balanced"
    goal_title: str = Field(default="", max_length=160)
    earnings_target: float = Field(default=0, ge=0, le=1000000, allow_inf_nan=False)
    hourly_estimate: float = Field(default=25, ge=1, le=1000, allow_inf_nan=False)
    availability: list[Availability] = Field(
        default_factory=lambda: [Availability(day=d) for d in range(5)], max_length=21)
    blocks: list[Block] = Field(default_factory=list, max_length=200)
    ideas: list[Idea] = Field(default_factory=list, max_length=100)

    @field_validator("timezone")
    @classmethod
    def valid_zone(cls, value):
        try:
            ZoneInfo(value)
        except (ZoneInfoNotFoundError, ValueError):
            raise ValueError("Choose a valid IANA timezone")
        return value

    @model_validator(mode="after")
    def unique_ids(self):
        ids = [b.id for b in self.blocks] + [i.id for i in self.ideas]
        if len(ids) != len(set(ids)):
            raise ValueError("Calendar and idea IDs must be unique")
        return self


class PreviewRequest(BaseModel):
    plan: WeekPlan
    engine: Literal["local", "gemini"] = "local"
    instructions: str = Field(default="", max_length=2000)


class Suggestion(BaseModel):
    blocks: list[Block] = Field(max_length=100)
    explanation: str = Field(max_length=4000)


def bounds(week: date, zone: str):
    if week.weekday() != 0:
        raise ValueError("Week must start on Monday")
    tz = ZoneInfo(zone)
    return datetime.combine(week, time(), tz), datetime.combine(week + timedelta(days=7), time(), tz)


def minutes(block: Block):
    return (block.end.astimezone(timezone.utc) - block.start.astimezone(timezone.utc)).total_seconds() / 60


def overlaps(a: Block, b: Block):
    return a.start < b.end and b.start < a.end


def validate_week(week: date, plan: WeekPlan):
    start, end = bounds(week, plan.timezone)
    for block in plan.blocks:
        if block.start < start or block.end > end:
            raise ValueError("Every block must be inside the selected week")
    ordered = sorted(plan.blocks, key=lambda b: b.start)
    for a, b in zip(ordered, ordered[1:]):
        if overlaps(a, b):
            raise ValueError(f'Conflict: "{a.title}" overlaps "{b.title}"')


def windows(week: date, plan: WeekPlan):
    tz = ZoneInfo(plan.timezone)
    result = []
    for window in plan.availability:
        day = week + timedelta(days=window.day)
        start = datetime.combine(day, time(window.start_hour), tz)
        end = datetime.combine(day, time(), tz) + timedelta(hours=window.end_hour)
        result.append((start, end))
    return sorted(result)


def sessions(plan, blocks):
    ordered = sorted((b for b in blocks if b.kind == "work"), key=lambda b: b.start)
    result = []
    for block in ordered:
        if result and (block.start - result[-1][-1].end).total_seconds() < plan.min_shift_gap_minutes * 60:
            result[-1].append(block)
        else:
            result.append([block])
    return result


def validate_shift_limits(plan, blocks):
    counts = {}
    for session in sessions(plan, blocks):
        elapsed = (session[-1].end.astimezone(timezone.utc) - session[0].start.astimezone(timezone.utc)).total_seconds() / 60
        if elapsed > plan.max_shift_minutes + .01:
            raise ValueError("Shift exceeds your elapsed-time limit, including breaks. Leave the full recovery gap between shifts.")
        day = session[0].start.astimezone(ZoneInfo(plan.timezone)).date()
        counts[day] = counts.get(day, 0) + 1
        if counts[day] > plan.max_shifts_per_day:
            raise ValueError("Too many shifts in one day. Check your shift limits in Settings.")


def rush_windows(week, plan):
    periods = {"lunch": [(11, 14)], "dinner": [(17, 21)],
               "both": [(11, 14), (17, 21)], "munchies": [(20, 23)], "flexible": [(0, 24)]}
    tz = ZoneInfo(plan.timezone)
    result = []
    for start, end in windows(week, plan):
        midnight = datetime.combine(start.date(), time(), tz)
        for a, z in periods[plan.rush_preset]:
            left, right = max(start, midnight + timedelta(hours=a)), min(end, midnight + timedelta(hours=z))
            if left < right:
                result.append((left.astimezone(timezone.utc), right.astimezone(timezone.utc)))
    return sorted(result)


def validate_suggestion(week: date, plan: WeekPlan, suggestion: Suggestion, now: datetime):
    validate_week(week, plan.model_copy(update={"blocks": plan.blocks + suggestion.blocks}))
    ids = [b.id for b in plan.blocks + suggestion.blocks] + [i.id for i in plan.ideas]
    if len(ids) != len(set(ids)):
        raise ValueError("Generated block IDs must be unique")
    available = windows(week, plan)
    for b in plan.blocks:
        if b.kind == "work" and b.start >= now and not any(a <= b.start and b.end <= z for a, z in available):
            raise ValueError(f'"{b.title}" is outside your availability. Move it or replan unlocked work first.')
    for b in suggestion.blocks:
        if b.kind not in ("work", "break") or b.locked:
            raise ValueError("Planner can only propose unlocked work and break blocks")
        if b.start < now:
            raise ValueError("Planner cannot schedule in the past")
        if not any(a <= b.start and b.end <= z for a, z in available):
            raise ValueError("Planner scheduled outside availability")
        if b.kind == "work" and minutes(b) > 80:
            raise ValueError("Work blocks cannot exceed 80 minutes without a break")
    validate_shift_limits(plan, [b for b in plan.blocks + suggestion.blocks if b.end > now])
    for b in suggestion.blocks:
        if not any(a <= b.start and b.end <= z for a, z in rush_windows(week, plan)):
            raise ValueError("Planner scheduled outside your selected rush preset")
    work = sum(minutes(b) for b in plan.blocks + suggestion.blocks if b.kind == "work")
    if work > plan.target_hours * 60 + .01:
        raise ValueError("Plan exceeds the weekly work target")
    # Existing manual blocks may have different durations. AI may not extend
    # them into uninterrupted work, even when it emits multiple short blocks.
    all_blocks = plan.blocks + suggestion.blocks
    new_ids = {b.id for b in suggestion.blocks if b.kind == "work"}
    ordered_work = sorted((b for b in all_blocks if b.kind == "work"), key=lambda b: b.start)
    for a, b in zip(ordered_work, ordered_work[1:]):
        if (a.id in new_ids or b.id in new_ids) and (b.start - a.end).total_seconds() < 15 * 60:
            raise ValueError("Work blocks need at least 15 minutes recovery between them")


def local_suggestion(week: date, plan: WeekPlan, now: datetime):
    """Fill free availability in 80-minute blocks with 15-minute recovery gaps."""
    from uuid import uuid4

    remaining = max(0, plan.target_hours * 60 - sum(minutes(b) for b in plan.blocks if b.kind == "work"))
    blocks = []
    ideas = sorted(plan.ideas, key=lambda i: {"high": 0, "normal": 1, "low": 2}[i.priority])
    tasks = [[i.title, i.minutes] for i in ideas] if plan.focus in ("balanced", "project") else []
    for start, end in rush_windows(week, plan):
        cursor = max(start, now).replace(second=0, microsecond=0)
        if cursor < now:
            cursor += timedelta(minutes=1)
        occupied = sorted(plan.blocks + blocks, key=lambda b: b.start)
        existing_sessions = sessions(plan, occupied)
        day = cursor.astimezone(ZoneInfo(plan.timezone)).date()
        if sum(group[0].start.astimezone(ZoneInfo(plan.timezone)).date() == day for group in existing_sessions) >= plan.max_shifts_per_day:
            continue
        # A new session requires the full recovery interval on both sides.
        for b in occupied:
            pad = timedelta(minutes=plan.min_shift_gap_minutes if b.kind == "work" else 0)
            if b.start - pad <= cursor < b.end + pad:
                cursor = b.end + pad
        next_start = min([b.start - timedelta(minutes=plan.min_shift_gap_minutes if b.kind == "work" else 0) for b in occupied if b.start >= cursor] + [end])
        deadline = min(end, next_start, cursor + timedelta(minutes=plan.max_shift_minutes))
        while remaining > 0 and cursor + timedelta(minutes=min(15, remaining)) <= deadline and len(blocks) < 98:
            length = min(80, remaining, (deadline - cursor).total_seconds() / 60)
            if tasks:
                length = min(length, tasks[0][1])
            title = tasks[0][0] if tasks else ("Gig earnings block" if plan.focus == "earnings" else "Gig work")
            stop = cursor + timedelta(minutes=length)
            blocks.append(Block(id=uuid4().hex, title=title, kind="work", start=cursor, end=stop))
            remaining -= length
            if tasks:
                tasks[0][1] -= length
                if tasks[0][1] <= 0:
                    tasks.pop(0)
            # No trailing break: recovery is included in the session ceiling.
            if remaining > 0 and stop + timedelta(minutes=30) <= deadline:
                blocks.append(Block(id=uuid4().hex, title="Snack break. For you this time." if plan.humor_enabled else "Recovery break", kind="break", start=stop, end=stop + timedelta(minutes=15)))
            cursor = stop + timedelta(minutes=15)
    focus_note = "Earnings work gets your available time; ideas stay in the inbox." if plan.focus == "earnings" else "Work-hour focus keeps ideas in the inbox." if plan.focus == "hours" else "Ideas are included in work hours, highest priority first."
    result = Suggestion(blocks=blocks, explanation=f"Built around your saved commitments and recurring availability. {focus_note} Recovery breaks count toward your shift ceiling, not your work-hour target. Your limits win over the weekly target; any shortfall stays visible. Lunch 11–2 and dinner 5–9 are general delivery-platform guidance, not local demand predictions. Munchie Patrol is an experimental late-night option.")
    validate_suggestion(week, plan, result, now)
    return result
