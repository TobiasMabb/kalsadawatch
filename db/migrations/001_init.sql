-- KalsadaWatch schema, migration 001
-- Rules live in the API; the database enforces shape, uniqueness, and spatial integrity.

CREATE EXTENSION IF NOT EXISTS postgis;
CREATE EXTENSION IF NOT EXISTS pgcrypto;

CREATE TYPE report_status AS ENUM
  ('new','verified','scheduled','fixed','duplicate','rejected','needs_info');

CREATE TYPE damage_type AS ENUM
  ('pothole','crack','alligator_cracking','rutting','edge_breakup','flooding',
   'drain_or_manhole','obstruction','other_issue','not_road_damage');

CREATE TABLE profiles (
  id            uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  display_name  text NOT NULL,
  role          text NOT NULL CHECK (role IN ('citizen','staff','admin')),
  language      text NOT NULL DEFAULT 'en' CHECK (language IN ('en','fil')),
  created_at    timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE areas (
  id        serial PRIMARY KEY,
  name      text NOT NULL,
  geometry  geography(MultiPolygon, 4326) NOT NULL
);
CREATE INDEX areas_geom_idx ON areas USING gist (geometry);

CREATE TABLE sensitive_points (
  id        serial PRIMARY KEY,
  type      text NOT NULL CHECK (type IN ('school','hospital','market','other')),
  name      text NOT NULL,
  location  geography(Point, 4326) NOT NULL
);
CREATE INDEX sensitive_points_geom_idx ON sensitive_points USING gist (location);

CREATE TABLE reports (
  id                  uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  tracking_code       text NOT NULL UNIQUE CHECK (tracking_code ~ '^KW-[0-9]{4}-[0-9A-Z]{5}$'),
  reporter_id         uuid REFERENCES profiles(id),
  reporter_contact    bytea,                       -- encrypted by the API, never public
  location            geography(Point, 4326) NOT NULL,
  location_accuracy_m real CHECK (location_accuracy_m >= 0),
  address_text        text,
  area_id             integer REFERENCES areas(id),
  damage_type         damage_type,
  severity            smallint CHECK (severity BETWEEN 1 AND 4),
  ai_damage_type      damage_type,
  ai_severity         smallint CHECK (ai_severity BETWEEN 1 AND 4),
  ai_confidence       real CHECK (ai_confidence BETWEEN 0 AND 1),
  status              report_status NOT NULL DEFAULT 'new',
  priority_score      real NOT NULL DEFAULT 0,
  parent_report_id    uuid REFERENCES reports(id),
  note                text CHECK (char_length(note) <= 280),
  public_note         text,
  created_at          timestamptz NOT NULL DEFAULT now(),
  updated_at          timestamptz NOT NULL DEFAULT now(),
  fixed_at            timestamptz,
  CHECK (parent_report_id IS NULL OR parent_report_id <> id),
  CHECK (status <> 'duplicate' OR parent_report_id IS NOT NULL)
);
CREATE INDEX reports_location_idx ON reports USING gist (location);
CREATE INDEX reports_status_priority_idx ON reports (status, priority_score DESC);

CREATE TABLE report_images (
  id            uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  report_id     uuid NOT NULL REFERENCES reports(id) ON DELETE CASCADE,
  storage_path  text NOT NULL,
  role          text NOT NULL DEFAULT 'before' CHECK (role IN ('before','after')),
  width         integer,
  height        integer,
  blurred_path  text,
  sha256        text NOT NULL
);
CREATE INDEX report_images_sha_idx ON report_images (sha256);

CREATE TABLE report_events (
  id           bigserial PRIMARY KEY,
  report_id    uuid NOT NULL REFERENCES reports(id) ON DELETE CASCADE,
  actor_id     uuid REFERENCES profiles(id),
  event_type   text NOT NULL,
  from_status  report_status,
  to_status    report_status,
  payload      jsonb NOT NULL DEFAULT '{}'::jsonb,
  created_at   timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX report_events_report_idx ON report_events (report_id, created_at);

CREATE TABLE report_confirmations (
  id           bigserial PRIMARY KEY,
  report_id    uuid NOT NULL REFERENCES reports(id) ON DELETE CASCADE,
  device_hash  text NOT NULL,
  created_at   timestamptz NOT NULL DEFAULT now(),
  UNIQUE (report_id, device_hash)
);

CREATE TABLE report_flags (
  id         bigserial PRIMARY KEY,
  report_id  uuid NOT NULL REFERENCES reports(id) ON DELETE CASCADE,
  reason     text NOT NULL,
  resolved   boolean NOT NULL DEFAULT false,
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE ai_runs (
  id               bigserial PRIMARY KEY,
  report_id        uuid REFERENCES reports(id) ON DELETE CASCADE,
  model            text NOT NULL,
  prompt_version   text NOT NULL,
  raw_response     jsonb,
  parsed_response  jsonb,
  latency_ms       integer,
  cost_estimate    numeric(10,6),
  created_at       timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE notifications (
  id         bigserial PRIMARY KEY,
  report_id  uuid NOT NULL REFERENCES reports(id) ON DELETE CASCADE,
  channel    text NOT NULL CHECK (channel IN ('in_app','email')),
  sent_at    timestamptz,
  status     text NOT NULL DEFAULT 'pending'
);

-- Assign an area automatically from the point (manual reassignment is still allowed).
CREATE FUNCTION assign_area() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  IF NEW.area_id IS NULL THEN
    SELECT a.id INTO NEW.area_id
    FROM areas a
    WHERE ST_Intersects(a.geometry, NEW.location)
    LIMIT 1;
  END IF;
  RETURN NEW;
END $$;
CREATE TRIGGER reports_assign_area BEFORE INSERT ON reports
  FOR EACH ROW EXECUTE FUNCTION assign_area();

CREATE FUNCTION touch_updated_at() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN NEW.updated_at = now(); RETURN NEW; END $$;
CREATE TRIGGER reports_touch BEFORE UPDATE ON reports
  FOR EACH ROW EXECUTE FUNCTION touch_updated_at();

-- Open reports of the same damage type within a radius, nearest first.
CREATE FUNCTION nearby_open_reports(
  p_lng double precision, p_lat double precision,
  p_type damage_type, p_radius_m double precision DEFAULT 20)
RETURNS TABLE (id uuid, tracking_code text, distance_m double precision)
LANGUAGE sql STABLE AS $$
  SELECT r.id, r.tracking_code,
         ST_Distance(r.location, ST_SetSRID(ST_MakePoint(p_lng, p_lat), 4326)::geography)
  FROM reports r
  WHERE r.damage_type = p_type
    AND r.status IN ('new','verified','scheduled','needs_info')
    AND ST_DWithin(r.location, ST_SetSRID(ST_MakePoint(p_lng, p_lat), 4326)::geography, p_radius_m)
  ORDER BY 3
$$;

-- Public view: the only shape the public API may read. No contact, no original image paths.
CREATE VIEW public_reports AS
SELECT r.id, r.tracking_code, r.location, r.address_text, r.area_id,
       r.damage_type, r.severity, r.status, r.public_note,
       r.created_at, r.updated_at, r.fixed_at,
       (SELECT count(*) FROM report_confirmations c WHERE c.report_id = r.id) AS confirmations
FROM reports r
WHERE r.status NOT IN ('rejected');

-- Database roles: defense in depth behind the API's own checks.
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'kw_public') THEN CREATE ROLE kw_public NOLOGIN; END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'kw_staff')  THEN CREATE ROLE kw_staff  NOLOGIN; END IF;
END $$;

REVOKE ALL ON ALL TABLES IN SCHEMA public FROM kw_public, kw_staff;
GRANT SELECT ON public_reports TO kw_public;
GRANT SELECT ON areas TO kw_public;
GRANT SELECT, INSERT, UPDATE ON reports, report_images, report_events,
      report_confirmations, report_flags, notifications TO kw_staff;
GRANT SELECT, INSERT ON ai_runs, profiles, sensitive_points TO kw_staff;
GRANT SELECT ON areas TO kw_staff;
GRANT USAGE ON ALL SEQUENCES IN SCHEMA public TO kw_staff;
