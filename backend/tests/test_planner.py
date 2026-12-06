from datetime import date, datetime, timedelta, timezone
import json
from unittest.mock import patch

import pytest
from fastapi import FastAPI
from fastapi.testclient import TestClient
from sqlalchemy import create_engine
from sqlalchemy.orm import Session
from sqlalchemy.pool import StaticPool

from app.database import Base, get_db
from app.models import User
from app.security import get_current_user
from app.planning import Block, WeekPlan, Idea, Suggestion, Availability, local_suggestion, validate_suggestion, validate_week, minutes
from app.routers import planner

WEEK = date(2030, 1, 7)
NOW = datetime(2030, 1, 7, tzinfo=timezone.utc)


def event(start="2030-01-07T11:00:00-05:00", end="2030-01-07T13:00:00-05:00", **kwargs):
    return Block(id="appointment", title="Appointment", start=start, end=end, locked=True, **kwargs)


def test_full_target_around_locked_commitment_and_ideas():
    plan = WeekPlan(blocks=[event()], ideas=[Idea(id="idea", title="Build business", minutes=90, priority="high")])
    suggestion = local_suggestion(WEEK, plan, NOW)
    validate_suggestion(WEEK, plan, suggestion, NOW)
    assert sum(minutes(b) for b in suggestion.blocks if b.kind == "work") < 1800
    assert suggestion.blocks[0].title == "Build business"
    assert plan.blocks[0].locked
    assert any(b.kind == "break" for b in suggestion.blocks)


def test_shortfall_and_no_availability():
    plan = WeekPlan(availability=[])
    assert local_suggestion(WEEK, plan, NOW).blocks == []
    assert local_suggestion(WEEK, WeekPlan(), NOW + timedelta(days=8)).blocks == []


def test_repeated_planning_does_not_duplicate_full_week():
    plan = WeekPlan()
    first = local_suggestion(WEEK, plan, NOW)
    plan.blocks.extend(first.blocks)
    assert local_suggestion(WEEK, plan, NOW).blocks == []


def test_existing_work_gets_recovery_gap():
    plan = WeekPlan(max_shifts_per_day=2, availability=[Availability(day=0, start_hour=8, end_hour=18)], blocks=[event(start="2030-01-07T08:00:00-05:00", end="2030-01-07T09:00:00-05:00", kind="work")])
    result = local_suggestion(WEEK, plan, NOW)
    assert result.blocks[0].start >= plan.blocks[0].end + timedelta(minutes=15)


def test_overlapping_events_and_invalid_week_rejected():
    with pytest.raises(ValueError, match="Conflict"):
        validate_week(WEEK, WeekPlan(blocks=[event(), event().model_copy(update={"id": "second"})]))
    with pytest.raises(ValueError, match="Monday"):
        validate_week(date(2030, 1, 8), WeekPlan())
    with pytest.raises(ValueError, match="inside"):
        validate_week(WEEK, WeekPlan(blocks=[event(start="2030-01-06T11:00:00-05:00", end="2030-01-06T12:00:00-05:00")]))


@pytest.mark.parametrize("start,end", [
    ("2030-01-07T11:00:00-05:00", "2030-01-07T12:00:00-05:00"),  # event overlap
    ("2030-01-07T19:00:00-05:00", "2030-01-07T20:00:00-05:00"),  # unavailable
    ("2030-01-07T09:00:00-05:00", "2030-01-07T10:30:00-05:00"),  # too long
])
def test_invalid_ai_suggestions_rejected(start, end):
    plan = WeekPlan(blocks=[event()])
    suggestion = Suggestion(blocks=[Block(id="new", title="Work", kind="work", start=start, end=end)], explanation="Draft")
    with pytest.raises(ValueError):
        validate_suggestion(WEEK, plan, suggestion, NOW)


def test_ai_cannot_bypass_breaks_by_splitting_work():
    a = Block(id="a", title="Work", kind="work", start="2030-01-07T09:00:00-05:00", end="2030-01-07T10:00:00-05:00")
    b = a.model_copy(update={"id": "b", "start": a.end, "end": a.end + timedelta(hours=1)})
    with pytest.raises(ValueError, match="recovery"):
        validate_suggestion(WEEK, WeekPlan(rush_preset="flexible"), Suggestion(blocks=[a, b], explanation=""), NOW)


@pytest.fixture
def client():
    engine = create_engine("sqlite://", connect_args={"check_same_thread": False}, poolclass=StaticPool)
    Base.metadata.create_all(engine)
    with Session(engine) as db:
        db.add_all([User(id=1, email="one@example.com", hashed_password="test"), User(id=2, email="two@example.com", hashed_password="test")])
        db.commit()
    app = FastAPI()
    app.include_router(planner.router)

    def session():
        with Session(engine) as db:
            yield db

    app.dependency_overrides[get_db] = session
    app.dependency_overrides[get_current_user] = lambda: User(id=1)
    with TestClient(app) as test_client:
        yield test_client, app
    engine.dispose()


def test_persistence_isolation_and_stale_writes(client):
    c, app = client
    path = f"/planner/weeks/{WEEK}"
    assert c.get(path).json()["plan"]["target_hours"] == 30
    payload = WeekPlan(blocks=[event()]).model_dump(mode="json")
    saved = c.put(path, json=payload)
    assert saved.status_code == 200
    assert saved.json()["version"] == 1
    assert c.put(path, json=payload).status_code == 409
    assert c.get(path).json()["plan"]["blocks"][0]["title"] == "Appointment"
    saved = c.put(path, json=saved.json())
    assert saved.json()["version"] == 2
    app.dependency_overrides[get_current_user] = lambda: User(id=2)
    assert c.get(path).json()["plan"]["blocks"] == []
    assert c.put(path, json=saved.json()).status_code == 409


def test_preview_does_not_save_and_gemini_not_configured(client):
    c, _ = client
    path = f"/planner/weeks/{WEEK}"
    payload = {"plan": WeekPlan().model_dump(mode="json"), "engine": "local"}
    response = c.post(path + "/preview", json=payload)
    assert response.status_code == 200
    assert 0 < response.json()["planned_hours"] < 30
    assert c.get(path).json()["plan"]["blocks"] == []
    payload["engine"] = "gemini"
    with patch.object(planner.settings, "gemini_api_key", ""):
        assert c.post(path + "/preview", json=payload).status_code == 503


def test_gemini_response_validation_and_provider_error(client):
    c, _ = client
    payload = {"plan": WeekPlan().model_dump(mode="json"), "engine": "gemini"}
    invalid = False

    class Response:
        def __init__(self, suggestion):
            self.suggestion = suggestion
        def raise_for_status(self):
            pass

        def json(self):
            return {"candidates": [{"content": {"parts": [{"text": json.dumps(self.suggestion)}]}}]}

    async def post(*args, **kwargs):
        assert "x-goog-api-key" in kwargs["headers"]
        prompt = kwargs['json']['contents'][0]['parts'][0]['text']
        suggestion = json.loads(prompt[prompt.index('{'):])['validated_draft']
        if invalid:
            suggestion['blocks'][0]['start'] = '2029-01-01T00:00:00Z'
        return Response(suggestion)

    with patch.object(planner.settings, "gemini_api_key", "test"), patch.object(planner.settings, "gemini_model", "test-model"), patch.object(planner.httpx.AsyncClient, "post", post):
        assert c.post(f"/planner/weeks/{WEEK}/preview", json=payload).status_code == 200
        invalid = True
        fallback = c.post(f"/planner/weeks/{WEEK}/preview", json=payload)
        assert fallback.status_code == 200
        assert fallback.json()['engine'] == 'local'
        assert fallback.json()['fallback_reason']
        assert c.get(f"/planner/weeks/{WEEK}").json()['plan']['blocks'] == []


def test_planner_requires_authentication():
    app = FastAPI()
    app.include_router(planner.router)
    with TestClient(app) as c:
        assert c.get(f"/planner/weeks/{WEEK}").status_code == 401


def test_provider_timeout_returns_valid_local_draft_without_saving(client):
    import httpx
    c, _ = client
    async def timeout(*args, **kwargs):
        raise httpx.ReadTimeout('provider timed out')
    with patch.object(planner.settings, 'gemini_api_key', 'test'), patch.object(planner.settings, 'gemini_model', 'test'), patch.object(planner.httpx.AsyncClient, 'post', timeout):
        result = c.post(f'/planner/weeks/{WEEK}/preview', json={'engine': 'gemini', 'plan': WeekPlan().model_dump(mode='json')})
    assert result.status_code == 200
    assert result.json()['engine'] == 'local'
    suggestion = Suggestion.model_validate(result.json()['suggestion'])
    validate_suggestion(WEEK, WeekPlan(), suggestion, NOW)
    assert c.get(f'/planner/weeks/{WEEK}').json()['plan']['blocks'] == []


def test_past_week_skips_provider_and_explains_no_windows(client):
    c, _ = client
    with patch.object(planner.settings, 'gemini_api_key', 'test'), patch.object(planner.settings, 'gemini_model', 'test'), patch.object(planner.httpx.AsyncClient, 'post') as provider:
        result = c.post('/planner/weeks/2020-01-06/preview', json={'engine': 'gemini', 'plan': WeekPlan().model_dump(mode='json')})
    assert result.status_code == 200
    assert result.json()['suggestion']['blocks'] == []
    assert 'next two weeks' in result.json()['fallback_reason']
    provider.assert_not_called()


def test_session_ceiling_includes_breaks_and_cannot_be_split_away():
    from app.planning import validate_shift_limits
    a = event(kind="work", start="2030-01-07T11:00:00-05:00", end="2030-01-07T12:20:00-05:00")
    blocks = [a.model_copy(update={"id": str(i), "start": a.start + timedelta(minutes=95*i), "end": a.end + timedelta(minutes=95*i)}) for i in range(3)]
    with pytest.raises(ValueError, match="elapsed-time"):
        validate_shift_limits(WeekPlan(), blocks)


def test_rush_presets_clip_to_availability_and_preserve_recovery():
    from app.planning import sessions
    plan = WeekPlan(max_shifts_per_day=2, availability=[Availability(day=0, start_hour=12, end_hour=21)])
    result = local_suggestion(WEEK, plan, NOW)
    groups = sessions(plan, result.blocks)
    assert len(groups) == 2
    assert groups[0][0].start.hour == 17  # noon local, clipped lunch
    assert groups[1][0].start - groups[0][-1].end >= timedelta(hours=2)
    for group in groups:
        assert group[-1].end - group[0].start <= timedelta(hours=4)
    assert all(b.start.astimezone(__import__('zoneinfo').ZoneInfo(plan.timezone)).weekday() == 0 for b in result.blocks)


def test_shorter_shift_and_plain_break_copy():
    plan = WeekPlan(max_shift_minutes=120, humor_enabled=False, rush_preset="dinner", availability=[Availability(day=0, start_hour=9, end_hour=22)])
    result = local_suggestion(WEEK, plan, NOW)
    assert result.blocks[-1].end - result.blocks[0].start <= timedelta(hours=2)
    assert any(b.title == "Recovery break" for b in result.blocks)
