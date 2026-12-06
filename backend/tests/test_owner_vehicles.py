from decimal import Decimal

import pytest
from fastapi import FastAPI
from fastapi.testclient import TestClient
from pydantic import ValidationError
from sqlalchemy import create_engine, select
from sqlalchemy.orm import Session
from sqlalchemy.pool import StaticPool

from app.config import Settings
from app.database import Base, get_db
from app.models import User, UserVehicle
from app.owner_seed import seed_owner
from app.security import get_current_user, verify_password
from app.routers import vehicles, auth


@pytest.fixture
def db():
    engine = create_engine('sqlite://', connect_args={'check_same_thread': False}, poolclass=StaticPool)
    Base.metadata.create_all(engine)
    with Session(engine) as session:
        yield session
    engine.dispose()


def test_owner_bootstrap_and_password_not_reset(db):
    config = Settings(_env_file=None, owner_email='owner@example.com', owner_password='TestOwnerPassword123!')
    seed_owner(db, config)
    owner = db.scalar(select(User))
    assert owner.email == 'owner@example.com'
    assert owner.hashed_password != config.owner_password.get_secret_value()
    assert verify_password('TestOwnerPassword123!', owner.hashed_password)
    old_hash = owner.hashed_password
    seed_owner(db, Settings(_env_file=None, owner_email='owner@example.com', owner_password='ChangedEnvPassword123!'))
    db.refresh(owner)
    assert owner.hashed_password == old_hash
    assert len(list(db.scalars(select(User)))) == 1
    app = FastAPI()
    app.include_router(auth.router)
    app.dependency_overrides[get_db] = lambda: db
    with TestClient(app) as client:
        assert client.post('/auth/login', json={'email': 'owner@example.com', 'password': 'TestOwnerPassword123!'}).status_code == 200
        assert client.post('/auth/login', json={'email': 'owner@example.com', 'password': 'wrongpassword'}).status_code == 401


def test_incomplete_and_weak_owner_settings_rejected():
    with pytest.raises(ValidationError):
        Settings(_env_file=None, owner_email='owner@example.com')
    with pytest.raises(ValidationError):
        Settings(_env_file=None, owner_email='owner@example.com', owner_password='short')
    with pytest.raises(ValidationError):
        Settings(_env_file=None, owner_email='owner@example.com', owner_password='é' * 40)


def test_custom_vehicle_and_search_index(db):
    db.add(User(id=1, email='driver@example.com', hashed_password='test'))
    db.commit()
    app = FastAPI()
    app.include_router(vehicles.router)
    app.dependency_overrides[get_db] = lambda: db
    app.dependency_overrides[get_current_user] = lambda: User(id=1)
    with TestClient(app) as c:
        payload = {'year': 2017, 'make': ' Custom Make ', 'model': ' Custom Model ', 'mpg_city': 22, 'mpg_highway': 31, 'mpg_combined': 26, 'fuel_price_per_gallon': 3.5}
        response = c.post('/vehicles', json=payload)
        assert response.status_code == 201, response.text
        assert response.json()['make'] == 'Custom Make'
        assert response.json()['catalog_id'] is None
        assert db.scalar(select(UserVehicle)).mpg_combined == Decimal('26')
        assert c.post('/vehicles', json={**payload, 'make': '   '}).status_code == 422
        assert c.post('/vehicles', json={**payload, 'mpg_combined': 0}).status_code == 422
        assert c.post('/vehicles', json={'year': 2017, 'make': 'Test', 'model': 'Model'}).status_code == 422
        results = c.get('/vehicles/catalog?q=toyota%20prius').json()
        assert results and all('toyota' in r['make'].lower() and 'prius' in r['model'].lower() for r in results)
        assert c.get('/vehicles/catalog?q=%25').json() == []
