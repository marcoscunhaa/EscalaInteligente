import shutil
import sqlite3
from datetime import date
from pathlib import Path

from escala_app import database as dbm
from escala_app import rules as R
from escala_app.pdf_export import export_week_pdf

REPO = Path(__file__).resolve().parent.parent
WEEK = R.week_days(date(2026, 11, 30))


def test_migrates_old_database(tmp_path, monkeypatch):
    old = tmp_path / "old.db"
    con = sqlite3.connect(old)
    con.executescript("""
        CREATE TABLE employees(id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL, role TEXT NOT NULL,
          store TEXT NOT NULL, shift1_start TEXT NOT NULL, shift1_end TEXT NOT NULL, shift2_start TEXT,
          shift2_end TEXT, target_hours REAL NOT NULL DEFAULT 42, active INTEGER NOT NULL DEFAULT 1);
        CREATE TABLE settings(id INTEGER PRIMARY KEY CHECK(id=1), open_days TEXT NOT NULL,
          target_hours REAL NOT NULL DEFAULT 42);
        INSERT INTO settings VALUES(1,'[0,1,2,3,4,5,6]',42);
        INSERT INTO employees(name,role,store,shift1_start,shift1_end) VALUES('Ana','Caixa','Loja','08:00','12:00');
    """)
    con.commit()
    con.close()
    monkeypatch.setenv("ESCALA_DB", str(old))
    dbm.init_db()
    dbm.init_db()  # idempotente
    s = dbm.get_settings()
    assert s["min_staff"] == 1 and s["sunday_weeks"] == 3 and s["open_days"] == list(range(7))
    assert [e["name"] for e in dbm.list_employees()] == ["Ana"]


def test_migrates_real_repo_database(tmp_path, monkeypatch):
    real = REPO / "escala.db"
    if not real.exists():
        return
    copy = tmp_path / "copy.db"
    shutil.copy(real, copy)
    monkeypatch.setenv("ESCALA_DB", str(copy))
    dbm.init_db()
    assert len(dbm.list_employees()) == 3
    assert dbm.get_settings()["sunday_weeks"] == 3


def test_roundtrip_generate_and_pdf(tmp_path, monkeypatch):
    monkeypatch.setenv("ESCALA_DB", str(tmp_path / "t.db"))
    dbm.init_db()
    for n in ("Ana Souza", "Bruno & Cia", "Carla"):
        dbm.insert_employee((n, "Vendedor", "Loja <Centro>", "08:00", "12:00", "14:00", "18:24", 42))
    dbm.upsert_holiday(WEEK[3], "Feriado fechado", False)
    emps = dbm.list_employees()
    hol = dbm.holidays_between(WEEK[0], WEEK[-1])
    res, _ = R.generate_week(WEEK, emps, set(range(7)), hol, min_staff=2)
    dbm.replace_assignments(WEEK[0], WEEK[-1], [(e, d.isoformat(), w) for e, m in res.items() for d, w in m.items()])
    assign = dbm.assignments_between(WEEK[0], WEEK[-1])
    assert all(len(m) == 7 for m in assign.values())
    out = tmp_path / "escala.pdf"
    export_week_pdf(out, WEEK, emps, assign, hol, set(range(7)))
    assert out.read_bytes().startswith(b"%PDF") and out.stat().st_size > 1500
    (Path(__file__).parent / "_last.pdf").write_bytes(out.read_bytes())
