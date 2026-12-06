# KalsadaWatch

Photo-to-report road damage reporting for Puerto Princesa. Portfolio prototype: a demo, not an official government channel.

Take a photo, confirm the location, and track the report on a public map until it is fixed. A vision model suggests the damage type and severity; people decide.

## Stack

SvelteKit PWA · FastAPI · PostgreSQL + PostGIS · MapLibre · Python worker for AI and image processing.

## Layout

| Folder | Purpose |
|---|---|
| `web/` | SvelteKit app (reporting flow, map, tracking, staff dashboard) |
| `api/` | FastAPI service and business rules (priority score, tracking codes) |
| `db/migrations/` | SQL schema, applied in order |
| `docs/` | Notes and test instructions |

## Run it locally

Database (PostgreSQL 16 with PostGIS):

```bash
createdb kw_test
psql kw_test -v ON_ERROR_STOP=1 -f db/migrations/001_init.sql
```

API tests:

```bash
cd api
python -m venv .venv && source .venv/bin/activate   # Windows: .venv\Scripts\activate
pip install -r requirements.txt
export KW_TEST_DSN=postgresql://postgres:postgres@localhost:5432/kw_test   # Windows: set KW_TEST_DSN=...
python -m pytest -q
```

Web:

```bash
cd web
npm install
npm test
npm run dev
```

## Status

Day 1: schema, access and spatial tests, priority and tracking logic, phone-test page. See `docs/day-1-phone-test.md`.
