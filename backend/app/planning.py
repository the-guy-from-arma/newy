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
    for start, end in windows(week, plan):
        cursor = max(start, now).replace(second=0, microsecond=0)
        if cursor < now:
            cursor += timedelta(minutes=1)
        while remaining > 0 and cursor + timedelta(minutes=min(15, remaining)) <= end and len(blocks) < 98:
            occupied = sorted(plan.blocks + blocks, key=lambda b: b.start)
            conflict = next((b for b in occupied if b.start < cursor + timedelta(minutes=15) and b.end + timedelta(minutes=15 if b.kind == "work" else 0) > cursor), None)
            if conflict:
                cursor = conflict.end + timedelta(minutes=15)
                continue
            next_start = min([b.start - timedelta(minutes=15) for b in occupied if b.start >= cursor] + [end])
            length = min(80, remaining, (next_start - cursor).total_seconds() / 60)
            if tasks:
                length = min(length, tasks[0][1])
            if length < 15 and length != remaining and not (tasks and length == tasks[0][1]):
                cursor += timedelta(minutes=15)
                continue
            title = tasks[0][0] if tasks else ("Gig earnings block" if plan.focus == "earnings" else "Gig work")
            stop = cursor + timedelta(minutes=length)
            blocks.append(Block(id=uuid4().hex, title=title, kind="work", start=cursor, end=stop))
            remaining -= length
            if tasks:
                tasks[0][1] -= length
                if tasks[0][1] <= 0:
                    tasks.pop(0)
            if remaining > 0 and stop + timedelta(minutes=15) <= next_start:
                blocks.append(Block(id=uuid4().hex, title="Recovery break", kind="break", start=stop, end=stop + timedelta(minutes=15)))
            cursor = stop + timedelta(minutes=15)
    focus_note = "Earnings work gets your available time; ideas stay in the inbox." if plan.focus == "earnings" else "Work-hour focus keeps ideas in the inbox." if plan.focus == "hours" else "Ideas are included in work hours, highest priority first."
    result = Suggestion(blocks=blocks, explanation=f"Built around your saved commitments and recurring availability. {focus_note} Recovery breaks do not count toward your target.")
    validate_suggestion(week, plan, result, now)
    return result
