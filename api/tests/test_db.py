"""Spatial and access-rule tests against a real PostGIS database.
Set KW_TEST_DSN, e.g. postgresql://postgres:postgres@localhost:5432/kw_test
"""
import os
import psycopg
import pytest

DSN = os.environ.get("KW_TEST_DSN")
pytestmark = pytest.mark.skipif(not DSN, reason="KW_TEST_DSN not set")

# Rough square around central Puerto Princesa (test fixture, not an official boundary).
AREA_WKT = "MULTIPOLYGON(((118.70 9.70, 118.80 9.70, 118.80 9.80, 118.70 9.80, 118.70 9.70)))"


@pytest.fixture()
def conn():
    with psycopg.connect(DSN, autocommit=False) as c:
        c.execute("TRUNCATE reports, areas, sensitive_points RESTART IDENTITY CASCADE")
        c.execute("INSERT INTO areas (name, geometry) VALUES ('Test area', ST_GeogFromText(%s))",
                  ("SRID=4326;" + AREA_WKT,))
        yield c
        c.rollback()


def add_report(c, code, lng, lat, dtype="pothole", status="new"):
    return c.execute(
        """INSERT INTO reports (tracking_code, location, damage_type, status)
           VALUES (%s, ST_SetSRID(ST_MakePoint(%s,%s),4326)::geography, %s, %s) RETURNING id""",
        (code, lng, lat, dtype, status)).fetchone()[0]


def test_area_assigned_by_point_in_polygon(conn):
    inside = add_report(conn, "KW-2026-AAAAA", 118.75, 9.75)
    outside = add_report(conn, "KW-2026-BBBBB", 119.50, 10.50)
    rows = dict(conn.execute("SELECT id, area_id FROM reports").fetchall())
    assert rows[inside] == 1
    assert rows[outside] is None  # out of area: flagged for review by the API


def test_nearby_finds_same_type_within_20m(conn):
    add_report(conn, "KW-2026-AAAAA", 118.7500, 9.7500)
    near = conn.execute("SELECT tracking_code, distance_m FROM nearby_open_reports(118.75010, 9.75000, 'pothole')").fetchall()
    assert [r[0] for r in near] == ["KW-2026-AAAAA"]
    assert near[0][1] < 20


def test_nearby_ignores_far_other_type_and_fixed(conn):
    add_report(conn, "KW-2026-AAAAA", 118.7500, 9.7500, "pothole")            # far
    add_report(conn, "KW-2026-BBBBB", 118.75001, 9.75000, "crack")             # wrong type
    add_report(conn, "KW-2026-CCCCC", 118.75001, 9.75000, "pothole", "fixed")  # closed
    far_query = conn.execute("SELECT * FROM nearby_open_reports(118.7600, 9.7500, 'pothole')").fetchall()
    assert far_query == []
    same_spot = conn.execute("SELECT tracking_code FROM nearby_open_reports(118.75, 9.75, 'pothole')").fetchall()
    assert [r[0] for r in same_spot] == ["KW-2026-AAAAA"]


def test_tracking_code_format_enforced(conn):
    with pytest.raises(psycopg.errors.CheckViolation):
        add_report(conn, "bad-code", 118.75, 9.75)


def test_duplicate_requires_parent(conn):
    with pytest.raises(psycopg.errors.CheckViolation):
        add_report(conn, "KW-2026-AAAAA", 118.75, 9.75, status="duplicate")


def test_confirmation_unique_per_device(conn):
    rid = add_report(conn, "KW-2026-AAAAA", 118.75, 9.75)
    conn.execute("INSERT INTO report_confirmations (report_id, device_hash) VALUES (%s,'d1')", (rid,))
    with pytest.raises(psycopg.errors.UniqueViolation):
        conn.execute("INSERT INTO report_confirmations (report_id, device_hash) VALUES (%s,'d1')", (rid,))


def test_public_role_cannot_read_contact_or_tables(conn):
    add_report(conn, "KW-2026-AAAAA", 118.75, 9.75)
    conn.execute("SET LOCAL ROLE kw_public")
    ok = conn.execute("SELECT tracking_code FROM public_reports").fetchall()
    assert len(ok) == 1
    with pytest.raises(psycopg.errors.InsufficientPrivilege):
        conn.execute("SELECT reporter_contact FROM reports")


def test_public_view_hides_rejected_and_has_no_contact_column(conn):
    add_report(conn, "KW-2026-AAAAA", 118.75, 9.75, status="rejected")
    cols = [d.name for d in conn.execute("SELECT * FROM public_reports LIMIT 0").description]
    assert "reporter_contact" not in cols and "note" not in cols
    assert conn.execute("SELECT count(*) FROM public_reports").fetchone()[0] == 0
