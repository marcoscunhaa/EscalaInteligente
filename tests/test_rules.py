from datetime import date, timedelta

from escala_app import rules as R

MON = date(2026, 11, 30)  # segunda-feira
WEEK = R.week_days(MON)
ALL_OPEN = set(range(7))


def emp(i, store="Loja", name=None, s1=("08:00", "12:00"), s2=("15:00", "19:00"), target=42):
    return {"id": i, "name": name or f"Func {i}", "role": "Vendedor", "store": store,
            "shift1_start": s1[0], "shift1_end": s1[1],
            "shift2_start": s2[0] if s2 else "", "shift2_end": s2[1] if s2 else "",
            "target_hours": target}


def worked(result, eid, week=WEEK):
    return [d for d in week if result[eid][d] == 1]


def test_easter_and_national_holidays():
    assert R.easter(2025) == date(2025, 4, 20)
    assert R.easter(2026) == date(2026, 4, 5)
    assert R.easter(2027) == date(2027, 3, 28)
    days = dict(R.national_holidays(2026))
    assert days[date(2026, 4, 3)] == "Sexta-feira Santa"
    assert days[date(2026, 12, 25)] == "Natal"
    assert len(days) == 10


def test_long_runs_across_boundary():
    w = {MON - timedelta(days=i) for i in range(1, 6)} | {MON}  # 6 dias seguidos
    assert R.long_runs(w) == [(MON - timedelta(days=5), MON)]
    assert R.run_hits(w, [MON])
    assert not R.long_runs({MON, MON + timedelta(days=1)})


def test_generate_five_days_and_coverage():
    emps = [emp(1), emp(2), emp(3)]
    res, alerts = R.generate_week(WEEK, emps, ALL_OPEN, {}, min_staff=2)
    for e in emps:
        assert len(worked(res, e["id"])) == 5
    for d in WEEK:
        assert sum(res[e["id"]][d] for e in emps) >= 2
    assert not any("pessoa(s) escalada(s)" in a.text for a in alerts)


def test_generate_avoids_six_in_a_row_from_previous_week():
    prev = {MON - timedelta(days=7) + timedelta(days=i): 1 for i in range(2, 7)}  # qua..dom
    ctx = {1: prev}
    res, _ = R.generate_week(WEEK, [emp(1)], ALL_OPEN, {}, context=ctx)
    assert res[1][MON] == 0  # segunda seguida criaria o 6º dia
    merged = {d for d, w in {**prev, **res[1]}.items() if w == 1}
    assert not R.run_hits(merged, WEEK)


def test_generate_sunday_off_after_streak():
    sunday = WEEK[6]
    ctx = {1: {sunday - timedelta(days=7): 1, sunday - timedelta(days=14): 1}}
    res, _ = R.generate_week(WEEK, [emp(1)], ALL_OPEN, {}, context=ctx, sunday_weeks=3)
    assert res[1][sunday] == 0


def test_closed_holiday_is_off_for_everyone():
    hol = {date(2026, 12, 2): {"name": "Feriado local", "open": 0}}
    emps = [emp(1), emp(2)]
    res, _ = R.generate_week(WEEK, emps, ALL_OPEN, hol)
    for e in emps:
        assert res[e["id"]][date(2026, 12, 2)] == 0
        assert len(worked(res, e["id"])) == 5


def test_week_with_fewer_than_five_open_days():
    hol = {date(2026, 12, 2): {"name": "X", "open": 0}}
    res, alerts = R.generate_week(WEEK, [emp(1)], {0, 1, 2, 3, 4}, hol)
    assert len(worked(res, 1)) == 4  # só 4 dias abertos
    assert not any("dia(s) de trabalho" in a.text for a in alerts)


def test_swap_keeps_five_days_and_same_store():
    emps = [emp(1), emp(2), emp(3, store="Outra")]
    res, _ = R.generate_week(WEEK, emps, ALL_OPEN, {})
    x = next(d for d in WEEK if res[1][d] != res[2][d])
    plan = R.plan_swap(1, 2, x, WEEK, res, emps)
    assert plan.ok, plan.message
    new = {k: dict(v) for k, v in res.items()}
    for eid, iso, w in plan.changes:
        new[eid][date.fromisoformat(iso)] = w
    assert len(worked(new, 1)) == 5 and len(worked(new, 2)) == 5
    assert new[1][x] != res[1][x]
    assert not R.plan_swap(1, 3, x, WEEK, res, emps).ok  # lojas diferentes


def test_swap_blocked_when_it_creates_six_in_a_row_across_weeks():
    # A trabalhou qua..dom da semana anterior (5 dias). Se passar a trabalhar na segunda, são 6
    # seguidos; nenhum dia de compensação desta semana consegue quebrar uma sequência anterior.
    prev = {MON - timedelta(days=7) + timedelta(days=i): 1 for i in range(2, 7)}
    a = {**prev, **{d: (0 if d.weekday() in (0, 6) else 1) for d in WEEK}}
    b = {d: (0 if d.weekday() in (1, 2) else 1) for d in WEEK}
    plan = R.plan_swap(1, 2, MON, WEEK, {1: a, 2: b}, [emp(1), emp(2)])
    assert not plan.ok
    assert "seis ou mais dias" in plan.message
    assert plan.changes == []


def test_swap_valid_same_scenario_without_previous_week():
    a = {d: (0 if d.weekday() in (0, 6) else 1) for d in WEEK}
    b = {d: (0 if d.weekday() in (1, 2) else 1) for d in WEEK}
    plan = R.plan_swap(1, 2, MON, WEEK, {1: a, 2: b}, [emp(1), emp(2)])
    assert plan.ok, plan.message


def test_swap_requires_generated_schedule():
    plan = R.plan_swap(1, 2, WEEK[0], WEEK, {}, [emp(1), emp(2)])
    assert not plan.ok and "Gere a escala" in plan.message


def test_analyze_week_flags_low_coverage_and_holiday():
    emps = [emp(1), emp(2)]
    res, _ = R.generate_week(WEEK, emps, ALL_OPEN, {}, min_staff=1)
    hol = {WEEK[2]: {"name": "Feriado teste", "open": 1}}
    alerts = R.analyze_week(WEEK, emps, res, ALL_OPEN, hol, min_staff=3)
    assert any("mínimo configurado é 3" in a.text for a in alerts)
    assert any(a.level == "info" and "Feriado teste" in a.text for a in alerts)


def test_analyze_week_empty_when_not_scheduled():
    assert R.analyze_week(WEEK, [emp(1)], {}, ALL_OPEN, {}) == []


def test_employee_alerts():
    ok = emp(1, s1=("08:00", "12:00"), s2=("14:00", "20:00"), target=50)  # 10 h/dia, 50 h/sem
    texts = " ".join(a.text for a in R.employee_alerts(ok))
    assert "44 h" in texts
    short = emp(1)  # 8 h/dia = 40 h, meta 42
    assert any("fecha 40 h" in a.text for a in R.employee_alerts(short))
    continuous = emp(1, s1=("09:00", "18:00"), s2=None, target=45)
    assert any("intervalo mínimo de 1 h" in a.text for a in R.employee_alerts(continuous))
    night = emp(1, s1=("06:00", "12:00"), s2=("14:00", "23:00"), target=75)
    assert any("Descanso" in a.text for a in R.employee_alerts(night))
    perfect = emp(1, s1=("08:00", "12:00"), s2=("14:00", "18:24"), target=42)
    assert not [a for a in R.employee_alerts(perfect) if a.level == "warn"]


# ------------------------------------------------ ajuste de horário para a meta
def test_hour_options_complete_the_target():
    e = emp(1)  # 08-12 + 15-19 = 40 h/sem, meta 42 -> faltam 24 min por dia
    assert R.below_target(e)
    opts = {o.key: o for o in R.hour_options(e)}
    assert set(opts) == {"later", "break", "earlier"}
    assert all(o.extra_min == 24 for o in opts.values())
    assert opts["later"].emp["shift2_end"] == "19:24"
    assert opts["break"].emp["shift2_start"] == "14:36"
    assert opts["earlier"].emp["shift1_start"] == "07:36"
    for o in opts.values():
        assert abs(R.shift_hours(o.emp) * 5 - 42) < 1e-9
        assert not R.below_target(o.emp)


def test_hour_options_respect_break_and_rest_limits():
    # intervalo de 1 h: voltar mais cedo quebraria o mínimo de 1 h, então não é oferecido
    e = emp(1, s1=("08:00", "12:00"), s2=("13:00", "17:00"))
    keys = {o.key for o in R.hour_options(e)}
    assert "break" not in keys and "later" in keys
    # entrar mais cedo que 00:00 não existe
    e = emp(2, s1=("00:10", "04:00"), s2=("05:00", "09:00"), target=45)
    assert "earlier" not in {o.key for o in R.hour_options(e)}


def test_plan_blocks_when_target_cannot_be_met_legally():
    over = emp(1, target=50)  # acima de 44 h por semana
    single = emp(2, s1=("08:00", "12:00"), s2=None)  # 4 h/dia: completar exigiria jornada contínua > 6 h
    ok = emp(3)
    adjustable, blocked = R.plan_hour_adjustments([over, single, ok])
    assert [e["id"] for e, _ in adjustable] == [3]
    assert {e["id"] for e, _ in blocked} == {1, 2}
    assert "44 h" in dict((e["id"], r) for e, r in blocked)[1]


def test_plan_ignores_people_already_at_or_above_target():
    exact = emp(1, s1=("08:00", "12:00"), s2=("14:00", "18:24"))  # 8,4 h = 42 h
    above = emp(2, target=36)
    assert R.plan_hour_adjustments([exact, above]) == ([], [])
