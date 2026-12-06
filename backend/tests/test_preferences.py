from datetime import date, datetime, timezone
from unittest.mock import patch

import pytest
from fastapi import FastAPI
from fastapi.testclient import TestClient
from sqlalchemy import create_engine
from sqlalchemy.orm import Session
from sqlalchemy.pool import StaticPool

from app.database import Base, get_db
from app.models import User, Shift
from app.preferences import Preferences
from app.planning import WeekPlan, Block, Suggestion
from app.routers import preferences, planner, shifts, vehicles
from app.security import get_current_user


@pytest.fixture
def client():
    engine=create_engine('sqlite://',connect_args={'check_same_thread':False},poolclass=StaticPool)
    Base.metadata.create_all(engine)
    with Session(engine) as db:
        db.add_all([User(id=1,email='one@example.com',hashed_password='test'),User(id=2,email='two@example.com',hashed_password='test')]);db.commit()
    app=FastAPI()
    for router in [preferences.router,planner.router,shifts.router,vehicles.router]:app.include_router(router)
    def session():
        with Session(engine) as db:yield db
    app.dependency_overrides[get_db]=session
    app.dependency_overrides[get_current_user]=lambda:User(id=1)
    with TestClient(app) as c:yield c,app,engine
    engine.dispose()


def rules():
    return Preferences(availability=[{'day':0,'start_hour':9,'end_hour':18}],focus='earnings',goal_title='Emergency fund',earnings_target=500).model_dump(mode='json')


def test_recurring_availability_overrides_weekly_requests_and_blocks_saturday(client):
    c,app,_=client
    payload=rules()
    saved=c.put('/preferences',json=payload)
    assert saved.status_code==200 and saved.json()['version']==1
    assert c.put('/preferences',json=payload).status_code==409
    for monday in ['2030-01-07','2030-01-14']:
        data=c.get('/planner/weeks/'+monday).json()
        assert data['plan']['availability']==payload['availability']
        assert data['plan']['goal_title']=='Emergency fund'
    rogue=WeekPlan(availability=[{'day':5,'start_hour':9,'end_hour':18}]).model_dump(mode='json')
    draft=c.post('/planner/weeks/2030-01-07/preview',json={'engine':'local','plan':rogue}).json()
    assert draft['shortfall_hours']>0
    assert all(datetime.fromisoformat(b['start']).weekday()==0 for b in draft['suggestion']['blocks'])
    assert any(b['title']=='Gig earnings block' for b in draft['suggestion']['blocks'])
    rogue['blocks']=[{'id':'sat','title':'Impossible work','kind':'work','start':'2030-01-12T10:00:00-05:00','end':'2030-01-12T11:00:00-05:00'}]
    assert c.put('/planner/weeks/2030-01-07',json=rogue).status_code==422
    app.dependency_overrides[get_current_user]=lambda:User(id=2)
    assert c.get('/preferences').json()['version']==0
    assert c.get('/preferences').json()['earnings_target']==0


def test_gemini_cannot_override_unavailable_days(client):
    c,_,_=client;c.put('/preferences',json=rules())
    response_body=Suggestion(explanation='Saturday',blocks=[Block(id='sat',title='Work',kind='work',start='2030-01-12T10:00:00-05:00',end='2030-01-12T11:00:00-05:00')]).model_dump_json()
    class Response:
        def raise_for_status(self):pass
        def json(self):return {'candidates':[{'content':{'parts':[{'text':response_body}]}}]}
    async def post(*args,**kwargs):
        assert 'Emergency fund' in kwargs['json']['contents'][0]['parts'][0]['text']
        return Response()
    with patch.object(planner.settings,'gemini_api_key','test'),patch.object(planner.settings,'gemini_model','test'),patch.object(planner.httpx.AsyncClient,'post',post):
        result=c.post('/planner/weeks/2030-01-07/preview',json={'engine':'gemini','plan':WeekPlan().model_dump(mode='json')})
        assert result.status_code==200
        assert result.json()['engine']=='local'
        assert result.json()['fallback_reason']
        assert all(datetime.fromisoformat(b['start']).weekday()==0 for b in result.json()['suggestion']['blocks'])
    assert c.get('/planner/weeks/2030-01-07').json()['plan']['blocks']==[]


def test_earned_income_uses_finished_shifts_without_double_counting_tips(client):
    c,_,engine=client
    with Session(engine) as db:
        for user,gross in [(1,125),(2,999)]:
            db.add(Shift(user_id=user,platform='Other',started_at=datetime(2030,1,8,14,tzinfo=timezone.utc),ended_at=datetime(2030,1,8,19,tzinfo=timezone.utc),gross_earnings=gross,tips=25,miles=40))
        db.commit()
    data=c.get('/planner/weeks/2030-01-07').json()
    assert data['earned']==125 and data['shift_count']==1 and data['completed_hours']==5


def test_manual_shift_entry_stores_mileage_times_earnings_and_fuel(client):
    c,_,_=client
    v=c.post('/vehicles',json={'make':'Custom','model':'Car','year':2020,'mpg_city':25,'mpg_highway':25,'mpg_combined':25,'fuel_price_per_gallon':4})
    assert v.status_code==201
    body={'platform':'Other','started_at':'2026-01-06T09:00:00Z','ended_at':'2026-01-06T12:00:00Z','gross_earnings':90,'tips':10,'miles':50}
    result=c.post('/shifts',json=body)
    assert result.status_code==201,result.text
    data=result.json();assert float(data['gas_cost'])==8 and float(data['miles'])==50 and data['metrics']['total_minutes']==180
    assert c.post('/shifts',json={**body,'ended_at':'2026-01-06T08:00:00Z'}).status_code==422
    assert c.patch('/shifts/'+str(data['id']),json={'ended_at':'2026-01-06T08:00:00Z'}).status_code==422


def test_invalid_preferences_rejected(client):
    c,_,_=client
    assert c.put('/preferences',json={**rules(),'timezone':'Not/AZone'}).status_code==422
    assert c.put('/preferences',json={**rules(),'availability':[{'day':6,'start_hour':19,'end_hour':9}]}).status_code==422
    assert c.put('/preferences',json={**rules(),'earnings_target':-1}).status_code==422
