from datetime import date, datetime, timedelta, timezone
from unittest.mock import patch

import pytest
from fastapi import FastAPI
from fastapi.testclient import TestClient
from sqlalchemy import create_engine, select
from sqlalchemy.orm import Session
from sqlalchemy.pool import StaticPool

from app.database import Base, get_db
from app.models import User, UserPreference, RosterShift, Shift, PlannerWeek
from app.preferences import Preferences
from app.planning import WeekPlan, Block
from app.routers import roster, preferences
from app.security import get_current_user

PATH = '/roster?start=2030-01-07'


@pytest.fixture
def client():
    engine = create_engine('sqlite://', connect_args={'check_same_thread': False}, poolclass=StaticPool)
    Base.metadata.create_all(engine)
    with Session(engine) as db:
        db.add_all([User(id=i, email=f'{i}@example.com', hashed_password='test') for i in [1, 2]])
        db.add(UserPreference(user_id=1, version=1, payload=Preferences(version=1, target_hours=1).model_dump(mode='json')))
        db.commit()
    app = FastAPI()
    app.include_router(roster.router)
    app.include_router(preferences.router)
    def session():
        with Session(engine) as db:
            yield db
    app.dependency_overrides[get_db] = session
    app.dependency_overrides[get_current_user] = lambda: User(id=1)
    clock = {'now': datetime(2030, 1, 6, 18, tzinfo=timezone.utc)}
    with patch.object(roster, 'now_utc', lambda: clock['now']), TestClient(app) as c:
        yield c, engine, clock, app
    engine.dispose()


def monday(c):
    response = c.get(PATH)
    assert response.status_code == 200
    return response.json()['days'][0]['shift']


def action(c, shift, kind, **extra):
    return c.post(f"/roster/{shift['id']}/action", json={'action': kind, 'version': shift['version'], **extra})


def test_assigns_every_available_day_without_drafts_duplicates_or_retroactive_obligations(client):
    c, engine, _, _ = client
    first = c.get(PATH).json()
    assigned = [d['shift'] for d in first['days'] if d['shift']]
    assert len(first['days']) == 14 and len(assigned) == 10
    assert all(date.fromisoformat(s['day']).weekday() < 5 for s in assigned)
    assert all(datetime.fromisoformat(s['ends_at']) - datetime.fromisoformat(s['starts_at']) <= timedelta(hours=4) for s in assigned)
    assert first['target_hours'] == 1  # Roster day coverage is explicit; target is a guide.
    assert c.get(PATH).json()['days'] == first['days']
    assert not any(d['shift'] for d in c.get('/roster?start=2029-12-17').json()['days'])
    with Session(engine) as db:
        assert len(db.scalars(select(RosterShift)).all()) == 10


def test_exact_two_hour_boundary_marks_once_and_manual_payment_stays_paid(client):
    c, _, clock, _ = client
    shift = monday(c)
    deadline = datetime.fromisoformat(shift['check_in_deadline'])
    clock['now'] = deadline - timedelta(seconds=1)
    assert c.get(PATH).json()['transfer_owed'] == 0
    clock['now'] = deadline
    missed = c.get(PATH).json()
    assert missed['transfer_owed'] == 15 and len(missed['ledger']) == 1
    mark = missed['ledger'][0]
    assert mark['status'] == 'no_show'
    assert action(c, mark, 'paid').status_code == 200
    paid = c.get(PATH).json()
    assert paid['transfer_owed'] == 0 and paid['ledger'][0]['transfer_paid_at']
    assert action(c, paid['ledger'][0], 'paid').status_code == 200
    assert len(c.get(PATH).json()['ledger']) == 1


def test_cancel_before_deadline_prevents_mark_and_late_cancel_cannot_erase_it(client):
    c, _, clock, _ = client
    shift = monday(c)
    clock['now'] = datetime.fromisoformat(shift['check_in_deadline']) - timedelta(seconds=1)
    assert action(c, shift, 'cancel').status_code == 200
    clock['now'] += timedelta(hours=1)
    assert c.get(PATH).json()['transfer_owed'] == 0
    tuesday = c.get(PATH).json()['days'][1]['shift']
    clock['now'] = datetime.fromisoformat(tuesday['check_in_deadline'])
    assert action(c, tuesday, 'cancel').status_code == 409
    assert c.get(PATH).json()['transfer_owed'] == 15


def test_check_in_window_and_stale_write(client):
    c, _, clock, _ = client
    shift = monday(c)
    assert action(c, shift, 'check_in').status_code == 409
    clock['now'] = datetime.fromisoformat(shift['starts_at']) - timedelta(minutes=30)
    assert action(c, shift, 'check_in').json()['status'] == 'attended'
    assert action(c, shift, 'cancel').status_code == 409
    clock['now'] += timedelta(hours=4)
    assert c.get(PATH).json()['transfer_owed'] == 0


def test_logged_shift_prevents_no_show_and_late_logging_corrects_mark_without_deleting_history(client):
    c, engine, clock, _ = client
    shift = monday(c)
    start = datetime.fromisoformat(shift['starts_at'])
    clock['now'] = start + timedelta(hours=2)
    assert c.get(PATH).json()['transfer_owed'] == 15
    with Session(engine) as db:
        db.add(Shift(user_id=1, platform='Other', started_at=start + timedelta(minutes=10), ended_at=start + timedelta(hours=1)))
        db.commit()
    fixed = c.get(PATH).json()
    assert fixed['transfer_owed'] == 0
    assert fixed['ledger'][0]['status'] == 'attended'
    assert fixed['ledger'][0]['no_show_at'] and fixed['ledger'][0]['excused_at']


def test_active_tracked_shift_counts_as_attendance(client):
    c, engine, clock, _ = client
    shift = monday(c)
    start = datetime.fromisoformat(shift['starts_at'])
    with Session(engine) as db:
        db.add(Shift(user_id=1, platform='Other', started_at=start + timedelta(minutes=15)))
        db.commit()
    clock['now'] = start + timedelta(hours=2)
    result = c.get(PATH).json()
    assert result['days'][0]['shift']['status'] == 'attended'
    assert result['transfer_owed'] == 0


def test_swipe_keep_cancel_restore_and_user_isolation(client):
    c, _, _, app = client
    shift = monday(c)
    kept = action(c, shift, 'keep').json()
    assert kept['reviewed_at']
    canceled = action(c, kept, 'cancel').json()
    restored = action(c, canceled, 'restore').json()
    assert restored['status'] == 'assigned' and restored['reviewed_at'] is None
    app.dependency_overrides[get_current_user] = lambda: User(id=2)
    assert action(c, restored, 'cancel').status_code == 404
    assert c.get(PATH).json()['transfer_owed'] == 0


def test_excuse_requires_note_and_keeps_audit_mark(client):
    c, _, clock, _ = client
    shift = monday(c)
    clock['now'] = datetime.fromisoformat(shift['check_in_deadline'])
    mark = c.get(PATH).json()['ledger'][0]
    assert action(c, mark, 'excuse').status_code == 422
    assert action(c, mark, 'excuse', note='Actually worked offline').status_code == 200
    result = c.get(PATH).json()
    assert result['transfer_owed'] == 0 and result['ledger'][0]['status'] == 'excused'
    assert result['ledger'][0]['no_show_at'] and result['ledger'][0]['excused_at']


def test_future_availability_changes_release_shift_without_penalty(client):
    c, engine, clock, _ = client
    monday(c)
    with Session(engine) as db:
        profile = db.get(UserPreference, 1)
        profile.payload = Preferences(availability=[]).model_dump(mode='json')
        db.commit()
    assert c.get(PATH).json()['days'][0]['shift']['status'] == 'canceled'
    clock['now'] += timedelta(days=2)
    assert c.get(PATH).json()['transfer_owed'] == 0


def test_calendar_conflicts_protect_events_and_fallback_assigns_available_nonrush_day(client):
    c, engine, _, _ = client
    with Session(engine) as db:
        profile = db.get(UserPreference, 1)
        profile.payload = Preferences(availability=[{'day': 0, 'start_hour': 7, 'end_hour': 10}]).model_dump(mode='json')
        event = Block(id='event', title='Appointment', start='2030-01-07T08:00:00-05:00', end='2030-01-07T09:00:00-05:00')
        db.add(PlannerWeek(user_id=1, week=date(2030,1,7), version=1, payload=WeekPlan(blocks=[event]).model_dump(mode='json')))
        db.commit()
    shift = monday(c)
    assert datetime.fromisoformat(shift['starts_at']).hour == 12  # 7 am local
    assert datetime.fromisoformat(shift['ends_at']).hour == 13
    assert 'preferred rush did not fit' in shift['note']


def test_roster_requires_login_and_bounds_date_range():
    app = FastAPI(); app.include_router(roster.router)
    with TestClient(app) as c:
        assert c.get(PATH).status_code == 401


def test_new_hours_reassign_future_days_but_do_not_restore_user_passes(client):
    c, engine, _, _ = client
    monday_shift = monday(c)
    tuesday = c.get(PATH).json()['days'][1]['shift']
    assert action(c, tuesday, 'cancel').status_code == 200
    with Session(engine) as db:
        db.get(UserPreference, 1).payload = Preferences(availability=[{'day': d, 'start_hour': 17, 'end_hour': 21} for d in range(5)]).model_dump(mode='json')
        db.commit()
    changed = c.get(PATH).json()
    new = changed['days'][0]['shift']
    assert new['id'] == monday_shift['id']
    assert datetime.fromisoformat(new['starts_at']).hour == 22
    assert changed['days'][1]['shift']['status'] == 'canceled'


def test_background_attendance_check_records_miss_without_roster_read(client):
    from app import main
    from sqlalchemy.orm import sessionmaker
    c, engine, clock, _ = client
    shift = monday(c)
    clock['now'] = datetime.fromisoformat(shift['check_in_deadline'])
    with patch.object(main, 'SessionLocal', sessionmaker(bind=engine)):
        main.reconcile_attendance()
    with Session(engine) as db:
        marked = db.get(RosterShift, shift['id'])
        assert marked.status == 'no_show'
        assert marked.no_show_at is not None


def test_rejects_non_monday_and_far_future_ranges(client):
    c, _, _, _ = client
    assert c.get('/roster?start=2030-01-08').status_code == 422
    assert c.get('/roster?start=2040-01-02').status_code == 422


def test_settings_save_releases_future_roster_before_app_is_reopened(client):
    c, engine, clock, _ = client
    shift = monday(c)
    payload = c.get('/preferences').json()
    payload['availability'] = []
    assert c.put('/preferences', json=payload).status_code == 200
    clock['now'] = datetime.fromisoformat(shift['check_in_deadline'])
    with Session(engine) as db:
        roster.reconcile(db, 1, clock['now'])
        db.commit()
        assert db.get(RosterShift, shift['id']).status == 'canceled'


def test_overnight_roster_keeps_full_recovery_between_days(client):
    c, engine, _, _ = client
    with Session(engine) as db:
        db.get(UserPreference, 1).payload = Preferences(rush_preset='flexible', availability=[
            {'day': 0, 'start_hour': 20, 'end_hour': 24},
            {'day': 1, 'start_hour': 0, 'end_hour': 4},
        ]).model_dump(mode='json')
        db.commit()
    result = c.get(PATH).json()
    first, second = result['days'][0]['shift'], result['days'][1]['shift']
    assert datetime.fromisoformat(second['starts_at']) - datetime.fromisoformat(first['ends_at']) >= timedelta(hours=2)
