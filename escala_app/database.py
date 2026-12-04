"""Acesso ao banco SQLite (sem dependência de interface gráfica)."""
from __future__ import annotations

import json
import os
import sqlite3
from contextlib import contextmanager
from datetime import date
from pathlib import Path

APP_DIR = Path(__file__).resolve().parent.parent


def db_path() -> Path:
    """Caminho do banco. A variável ESCALA_DB permite usar outro arquivo (testes)."""
    override = os.environ.get("ESCALA_DB")
    return Path(override) if override else APP_DIR / "escala.db"


@contextmanager
def connect():
    con = sqlite3.connect(db_path())
    con.row_factory = sqlite3.Row
    con.execute("PRAGMA foreign_keys=ON")
    try:
        yield con
        con.commit()
    except Exception:
        con.rollback()
        raise
    finally:
        con.close()


def _columns(con, table: str) -> set[str]:
    return {r["name"] for r in con.execute(f"PRAGMA table_info({table})")}


def init_db() -> None:
    """Cria as tabelas e migra bancos criados pela versão anterior."""
    with connect() as c:
        c.execute("""CREATE TABLE IF NOT EXISTS employees(
            id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL, role TEXT NOT NULL,
            store TEXT NOT NULL, shift1_start TEXT NOT NULL, shift1_end TEXT NOT NULL,
            shift2_start TEXT, shift2_end TEXT, target_hours REAL NOT NULL DEFAULT 42,
            active INTEGER NOT NULL DEFAULT 1)""")
        c.execute("""CREATE TABLE IF NOT EXISTS settings(
            id INTEGER PRIMARY KEY CHECK(id=1), open_days TEXT NOT NULL,
            target_hours REAL NOT NULL DEFAULT 42)""")
        c.execute("""INSERT OR IGNORE INTO settings(id,open_days,target_hours)
            VALUES(1,'[0,1,2,3,4,5,6]',42)""")
        c.execute("""CREATE TABLE IF NOT EXISTS assignments(
            id INTEGER PRIMARY KEY AUTOINCREMENT, employee_id INTEGER NOT NULL,
            work_date TEXT NOT NULL, worked INTEGER NOT NULL,
            UNIQUE(employee_id,work_date),
            FOREIGN KEY(employee_id) REFERENCES employees(id))""")
        # Migrações da versão 2
        if "min_staff" not in _columns(c, "settings"):
            c.execute("ALTER TABLE settings ADD COLUMN min_staff INTEGER NOT NULL DEFAULT 1")
        if "sunday_weeks" not in _columns(c, "settings"):
            c.execute("ALTER TABLE settings ADD COLUMN sunday_weeks INTEGER NOT NULL DEFAULT 3")
        c.execute("""CREATE TABLE IF NOT EXISTS holidays(
            day TEXT PRIMARY KEY, name TEXT NOT NULL, open INTEGER NOT NULL DEFAULT 1)""")


# ---------------------------------------------------------------- configurações
def get_settings() -> dict:
    with connect() as c:
        row = c.execute("SELECT * FROM settings WHERE id=1").fetchone()
    return {
        "open_days": sorted(json.loads(row["open_days"])),
        "min_staff": int(row["min_staff"]),
        "sunday_weeks": int(row["sunday_weeks"]),
    }


def save_open_days(days: list[int]) -> None:
    with connect() as c:
        c.execute("UPDATE settings SET open_days=? WHERE id=1", (json.dumps(sorted(days)),))


def save_rules(min_staff: int, sunday_weeks: int) -> None:
    with connect() as c:
        c.execute("UPDATE settings SET min_staff=?, sunday_weeks=? WHERE id=1",
                  (int(min_staff), int(sunday_weeks)))


# ------------------------------------------------------------------ funcionários
def list_employees() -> list[dict]:
    with connect() as c:
        rows = c.execute("SELECT * FROM employees WHERE active=1 ORDER BY store, name").fetchall()
    return [dict(r) for r in rows]


def get_employee(emp_id: int) -> dict | None:
    with connect() as c:
        row = c.execute("SELECT * FROM employees WHERE id=?", (emp_id,)).fetchone()
    return dict(row) if row else None


def insert_employee(data: tuple) -> None:
    """data = (nome, função, loja, e1, s1, e2, s2, meta)"""
    with connect() as c:
        c.execute("""INSERT INTO employees(name,role,store,shift1_start,shift1_end,
                     shift2_start,shift2_end,target_hours) VALUES(?,?,?,?,?,?,?,?)""", data)


def update_employee(emp_id: int, data: tuple) -> None:
    with connect() as c:
        c.execute("""UPDATE employees SET name=?,role=?,store=?,shift1_start=?,shift1_end=?,
                     shift2_start=?,shift2_end=?,target_hours=? WHERE id=?""", (*data, emp_id))


def deactivate_employee(emp_id: int) -> None:
    with connect() as c:
        c.execute("DELETE FROM assignments WHERE employee_id=?", (emp_id,))
        c.execute("UPDATE employees SET active=0 WHERE id=?", (emp_id,))


# ----------------------------------------------------------------------- feriados
def list_holidays() -> list[dict]:
    with connect() as c:
        rows = c.execute("SELECT * FROM holidays ORDER BY day").fetchall()
    return [dict(r) for r in rows]


def holidays_between(start: date, end: date) -> dict[date, dict]:
    with connect() as c:
        rows = c.execute("SELECT * FROM holidays WHERE day BETWEEN ? AND ?",
                         (start.isoformat(), end.isoformat())).fetchall()
    return {date.fromisoformat(r["day"]): {"name": r["name"], "open": int(r["open"])} for r in rows}


def upsert_holiday(day: date, name: str, open_: bool) -> None:
    with connect() as c:
        c.execute("INSERT OR REPLACE INTO holidays(day,name,open) VALUES(?,?,?)",
                  (day.isoformat(), name, int(open_)))


def add_holidays_if_missing(items: list[tuple[date, str]], open_: bool = True) -> int:
    """Importa feriados sem sobrescrever os que já existem. Retorna quantos entraram."""
    added = 0
    with connect() as c:
        for day, name in items:
            cur = c.execute("INSERT OR IGNORE INTO holidays(day,name,open) VALUES(?,?,?)",
                            (day.isoformat(), name, int(open_)))
            added += cur.rowcount
    return added


def set_holiday_open(day: date, open_: bool) -> None:
    with connect() as c:
        c.execute("UPDATE holidays SET open=? WHERE day=?", (int(open_), day.isoformat()))


def delete_holiday(day: date) -> None:
    with connect() as c:
        c.execute("DELETE FROM holidays WHERE day=?", (day.isoformat(),))


# ---------------------------------------------------------------------- escalas
def assignments_between(start: date, end: date) -> dict[int, dict[date, int]]:
    """{id_funcionário: {data: trabalhou(1)/folga(0)}} para o intervalo."""
    with connect() as c:
        rows = c.execute("SELECT employee_id, work_date, worked FROM assignments "
                         "WHERE work_date BETWEEN ? AND ?",
                         (start.isoformat(), end.isoformat())).fetchall()
    out: dict[int, dict[date, int]] = {}
    for r in rows:
        out.setdefault(r["employee_id"], {})[date.fromisoformat(r["work_date"])] = int(r["worked"])
    return out


def replace_assignments(start: date, end: date, rows: list[tuple[int, str, int]]) -> None:
    """Apaga o intervalo e grava as novas linhas (id, data ISO, trabalhou)."""
    with connect() as c:
        c.execute("DELETE FROM assignments WHERE work_date BETWEEN ? AND ?",
                  (start.isoformat(), end.isoformat()))
        c.executemany("INSERT OR REPLACE INTO assignments(employee_id,work_date,worked) VALUES(?,?,?)", rows)


def update_assignments(rows: list[tuple[int, str, int]]) -> None:
    with connect() as c:
        c.executemany("UPDATE assignments SET worked=? WHERE employee_id=? AND work_date=?",
                      [(worked, emp, day) for emp, day, worked in rows])
