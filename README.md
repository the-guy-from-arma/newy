# GigOS

GigOS is an independent driver companion for gig-work routes. Its route-board UI is designed to run beside delivery platforms, organizing shift distance, speed summaries, vehicle costs, recovery breaks, and earnings. It does not connect to Uber, DoorDash, Grubhub, Instacart, Amazon Flex, or any third-party gig platform API.

> GigOS is an independent driver companion for route, mileage, speed-summary, break, vehicle-cost, and earnings tracking. Not affiliated with Uber, DoorDash, Grubhub, Instacart, Amazon Flex, or any delivery platform.

## Work & life planner (v0.3.0)

### Assigned roster and personal accountability (v0.7.0)

The main **Schedule** screen issues a saved, two-week roster automatically:
one shift with a day, start and end on each available day that has a free future
window. It prefers rush windows, clips to availability and the elapsed shift cap,
and protects saved calendar events. If no rush fits, it uses a free availability
window. The weekly hour target is a guide for this daily roster, not a reason to
leave an available day empty. Past starts never create new obligations. User
cancellations stay canceled; settings/event changes reassign future shifts where
possible or release them without a penalty. Events & ideas opens the advanced
planner; the saved roster remains the attendance source of truth.

**Swipe my days** lets you swipe right / ✓ to confirm, left / ✕ to cancel a day.
Choices save immediately. Canceled future days can be restored if they still fit.

A newly issued shift becomes a **no call / no show** two hours after its start
when there is no check-in, overlapping logged shift, or timely cancellation.
Check-in opens one hour before start. A server loop checks attendance each minute,
including while the PWA is closed; the UI also refreshes once per minute. It marks
exactly **$15 owed** per missed shift. The owner manually transfers money to their
separate account, then clicks **I transferred $15**. GigOS has no bank connection
and never transfers money. Account nickname is editable in Settings. Paid marks
stay in attendance history. A reasoned correction or later logged attendance
removes the amount owed while retaining the original mark and transfer history.
All roster and ledger operations are scoped to the authenticated account.

### Plan ahead and Gemini recovery (v0.6.0)

**View next two weeks** on the overview opens 14 dated workdays, including saved
shifts, events, protected days off, and separate hour totals/shortfalls for each
week. Build a two-week local draft, review both weeks, then accept and save.
Existing commitments are preserved. Each week remains independently versioned;
if one save conflicts, the screen reports which week saved and offers a reload.
Earlier/later controls let you browse any pair of adjacent weeks. On Sundays,
the main weekly overview opens on the upcoming Monday.

Gemini now uses a compact provider schema to avoid Google's schema-complexity
rejection, then personalizes a deterministic, validated schedule. It cannot move,
extend, add or remove time blocks. Invalid provider output or provider failures
return a clearly labeled local draft instead of a dead-end 502. Empty or past
windows skip the provider and explain why nothing fits. Preview never saves.

### Short shifts and rush presets (v0.5.0)

Open **Rush presets & limits** on the overview, or Settings → Availability & goals.
Select lunch (11 am–2 pm), dinner (5–9 pm), either rush, experimental late-night
Munchie Patrol (8–11 pm), or flexible availability. Windows use the account timezone
and are clipped to recurring availability. Lunch/dinner are general guidance from
[DoorDash](https://dasher.doordash.com/en-us/blog/busiest-hours-days-to-dash) and
[Uber](https://help.uber.com/driving-and-delivering/article/food-delivery-best-times-and-tips?nodeId=f9e19e62-9704-46cd-8db4-6390650d5ad5),
not local demand statistics. The late-night preset is experimental.

Defaults: four-hour elapsed shift ceiling including breaks, one shift per day,
and two hours recovery between separate shifts. Choose a shorter ceiling or
explicitly allow two shifts per day. Both planners enforce these rules on the
server and show a weekly target shortfall rather than stretching shifts.
Replan to replace old unlocked work; locked work must be adjusted manually if it
exceeds new limits. Actual historical shift logs remain unrestricted. Playful
break titles can be disabled using the humor switch.

### Personal workspace redesign (v0.4.0)

GigOS now opens on a responsive overview with a weekly agenda, protected days,
logged shift earnings, hour and income targets, an idea shelf, and a planning
panel. Desktop screens have sidebar navigation; phones use bottom navigation.
Light, dark, and device appearance modes update the full workspace. The selected
mode is saved locally and synced to account preferences when available.

**Settings → Availability & goals** saves recurring availability for every week
and device. An unchecked day is unavailable to the planners. The backend loads
these account rules itself, so stale or altered weekly payloads cannot override
them. Existing work that conflicts with changed rules is flagged. Replanning
removes future unlocked work before making a draft; locked conflicting work must
be moved or unlocked by the user. Personal events remain valid on unavailable
work days. If the available windows cannot hold the hour target, the plan shows
the shortfall.

Choose balanced, income, project, or work-hour focus, name a goal, and optionally
set a weekly gross earnings target and an estimated hourly rate. Income/hour
focus dedicates local-planner blocks to gig work; project/balanced focus includes
prioritized ideas. Gemini receives these goals and saved planning notes in
addition to the weekly calendar. Earnings targets/rates are user assumptions,
not demand predictions or guaranteed income. The hour budget remains a limit.

**Mileage is manual by default.** End a live shift or log a completed one with
explicit start/end dates and times, gross earnings, included tips, expenses,
and confirmed mileage. Choose total miles or starting/ending odometer readings.
GPS is opt-in under mileage preferences, requires a separate start action during
a live shift, and works only while the PWA is active. A final mileage total can
always be corrected. Confirmed miles drive the vehicle's fuel estimate.

Gross earnings already include tips; the tip field is a breakdown, not additional
income. Overview earnings count finished shifts in the selected week, attributed
to the week in which the shift ends. Logged hours count the portion within the
week. Planning rules use the account's IANA timezone; calendar display and manual
time entry use the device timezone.

New authenticated endpoints: `GET /preferences` and `PUT /preferences`, with
version checks for edits from multiple devices. Migration `202612060008` adds
account preferences without replacing existing calendars, shifts, or accounts.

The app opens on **Plan**, your weekly scheduling dashboard. Set a work target
(30 hours by default), choose available days and hours, add personal commitments,
and capture ideas with estimated duration and priority. Work, events, and recovery
breaks have separate calendar styles. Tap an unlocked block to edit its time or
notes; use its menu to lock, unlock, or delete it.

**Build local plan** fills available time around existing blocks, prioritizes
ideas, and leaves 15-minute recovery breaks between work blocks of at most 80
minutes. Breaks do not count toward work hours. The planner reports any unfilled
hours instead of scheduling outside your availability. Logged hours come from
finished shifts and are shown separately from planned hours.

**Ask Gemini** uses the same calendar and validation rules, plus your written
preferences. Clicking it sends the selected week's events, ideas, availability,
and preferences to Google's Gemini API. The local planner stays available without
an AI connection. Configure these on the backend service only:

```text
GEMINI_API_KEY=<your Google AI Studio key>
GEMINI_MODEL=<an available Gemini model ID for your account>
```

Model IDs are configurable so the deployment can follow model availability.
The integration uses Google's [generateContent API](https://ai.google.dev/api/generate-content)
with structured JSON output. Keys never enter the frontend build or calendar data.
Missing configuration disables the Gemini button. Provider failures or invalid AI
responses leave the saved calendar untouched.

Review a draft before **Accept & save draft**. **Replan future unlocked work**
proposes replacing only future unlocked work and breaks; personal events, past
blocks, and locked commitments remain. Saving any calendar change discards an old
draft. Multiple-device edits use version checks: reload after a conflict.

Calendars and idea inboxes are saved per account and week in PostgreSQL. The
calendar's default timezone is America/New_York; displayed event times and entry
use the device timezone. Availability uses the calendar timezone. Monday begins
each week. The Home, Breaks, Week reports, and Garage tabs remain available.

Deployment runs `alembic upgrade head`, including the new `planner_weeks` table.
GitHub Actions runs backend tests, database migration, Flutter analysis,
widget tests, and a release PWA build on pushes and pull requests.

### Owner login and vehicle entry (v0.3.1)

Set `OWNER_EMAIL` and `OWNER_PASSWORD` together on the backend service to create
the initial owner login on startup. Use a generated password of at least 12
characters and at most 72 UTF-8 bytes. The database stores its bcrypt hash.
Startup only creates a missing account: it never overwrites an existing user's
password, and changing this environment variable is not a password-reset flow.
Keep real credentials in Railway, never in this repository. The owner uses the
normal email/password login screen and has the same private scheduling workspace
as other accounts.

Vehicle setup now has a searchable common-vehicle catalog. Search by make,
model, year, or a combination and select a result to autofill its details. All
fields remain editable; editing a catalog result switches the saved profile to
custom values. Any make or model can be entered without a catalog match. Custom
profiles require a year (1980–2035), make, model, combined MPG, and fuel price;
blank city/highway MPG fields use combined MPG. MPG is an estimate supplied by
the catalog or user, not an external manufacturer lookup. The catalog API also
supports `q`, `year`, and `make` query filters.

### Runtime stack

- Flutter Web mobile-first PWA frontend
- FastAPI backend
- PostgreSQL
- SQLAlchemy + Alembic
- JWT authentication with bcrypt password hashing
- Docker Compose for local development
- Railway-compatible root Dockerfile

## Repository Layout

```text
.
|-- backend
|   |-- alembic
|   |-- app
|   |   |-- routers
|   |   |-- calculations.py
|   |   |-- config.py
|   |   |-- database.py
|   |   |-- main.py
|   |   |-- models.py
|   |   |-- schemas.py
|   |   `-- security.py
|   |-- tests
|   |-- Dockerfile
|   `-- requirements.txt
|-- frontend
|   |-- lib
|   |-- web
|   `-- Dockerfile
|-- docker-compose.yml
|-- Dockerfile
|-- railway.json
`-- .env.example
```

## Local Development

```bash
cp .env.example .env
docker compose up --build
```

Services:

- Frontend: http://localhost:3000
- Backend API: http://localhost:8000
- API docs: http://localhost:8000/docs
- PostgreSQL: localhost:5432
- Health: http://localhost:8000/health

## Railway Deployment

1. Create a Railway project.
2. Add a Railway PostgreSQL service.
3. Deploy this repository as a Dockerfile service. Railway detects the root `Dockerfile`.
4. Set these variables on the app service:

```text
DATABASE_URL=${{Postgres.DATABASE_URL}}
JWT_SECRET=<strong random secret>
JWT_ALGORITHM=HS256
ACCESS_TOKEN_EXPIRE_MINUTES=10080
CORS_ORIGINS=https://your-railway-domain.up.railway.app
SEED_DEMO_ACCOUNTS=false
```

The root Dockerfile builds Flutter Web to `build/web`, copies it into the FastAPI image, runs migrations, and serves the PWA and API from the same Railway service. The healthcheck path is `/health`.

## iPhone PWA Install

This repo is set up for the fastest iPhone path: install the Railway-hosted Flutter Web app as a Safari PWA.

1. Deploy GigOS to Railway.
2. Open the Railway app URL in Safari on the iPhone.
3. Tap the Safari share button.
4. Tap **Add to Home Screen**.
5. Launch GigOS from the new home-screen icon.

The frontend includes a web manifest, Apple mobile web app tags, theme color, and app icons. GPS route recording requires HTTPS, which Railway provides on deployed services.

## API Routes

- `POST /auth/register`
- `POST /auth/login`
- `GET /me`
- `POST /shifts/start`
- `POST /shifts`
- `PATCH /shifts/{id}/end`
- `PATCH /shifts/{id}`
- `GET /shifts`
- `GET /shifts/{id}`
- `DELETE /shifts/{id}`
- `POST /shifts/{id}/breaks/start`
- `PATCH /breaks/{id}/end`
- `GET /reports/weekly`
- `GET /export/csv`
- `GET /vehicles/catalog`
- `GET /vehicles`
- `GET /vehicles/active`
- `POST /vehicles`
- `PATCH /vehicles/{id}/active`
- `GET /health`

## Calculation Rules

- `total_minutes = ended_at - started_at`
- `gross_hourly = gross_earnings / hours`
- `tax_set_aside = gross_earnings * 0.20`
- `maintenance_reserve = miles * 0.15`
- `net_profit = gross_earnings - gas_cost - other_expenses - tax_set_aside - maintenance_reserve`
- `net_hourly = net_profit / hours`
- `earnings_per_mile = gross_earnings / miles`

Break companion:

- Every 80 minutes: prompt for a driver-confirmed rest break
- 8 hours: fatigue warning

Vehicle profile:

- GigOS seeds a common-vehicle MPG catalog at startup.
- Drivers can add a catalog vehicle and set fuel price per gallon.
- Only one vehicle can be active per user.
- New shifts attach the active vehicle and can estimate gas cost from `miles / mpg_combined * fuel_price_per_gallon` when manual gas cost is not entered.

Route recorder:

- During an active shift, the driver can start GPS summary tracking to record traveled mileage, average MPH, and maximum MPH.
- GigOS stores route totals only; it does not store a breadcrumb trail of raw GPS positions.
- Recorded miles feed fuel estimates and the `$0.15` per-mile vehicle wear reserve.
- The current Flutter Web/PWA version records reliably only while the GigOS screen remains active. Reliable tracking in the background while Uber, DoorDash, or another app is foregrounded requires a native iOS/Android Flutter release with background-location permissions and the required platform disclosures.

Break safety plan:

- GigOS prompts for a 15 minute recovery stop after 80 minutes online.
- Five completed deliveries since the previous break require a stop before another delivery can be counted.
- The driver finds a safe rest stop and taps arrival only after safely parking; GigOS does not suggest or save a rest destination.
- An 8 hour shift produces a fatigue warning. These configurable in-app safety rules are not a representation of every jurisdiction's labor or driving-rest requirements.

Versioning:

- The app footer displays its release and build number.
- Every shipped UI or behavior update increments the build number in `frontend/pubspec.yaml`.

## Security Notes

- Passwords are hashed with bcrypt.
- Access tokens are signed JWTs with expiration.
- GigOS never stores delivery platform passwords.
- GigOS performs no scraping.
- GigOS does not use third-party gig platform APIs.

## Tests

Backend:

```bash
cd backend
pip install -r requirements-dev.txt
pytest
```

Flutter Web:

```bash
cd frontend
flutter pub get
flutter analyze
flutter build web --release --dart-define=API_BASE_URL=http://localhost:8000
```
