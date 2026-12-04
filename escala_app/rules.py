"""Regras de negócio da escala: jornada, feriados, geração 5x2, trocas e conferências.

Este módulo não depende da interface gráfica, o que permite testá-lo isoladamente.
Os funcionários são dicionários (ver database.list_employees) e as escalas são
mapas {id_funcionário: {data: 1 (trabalha) | 0 (folga)}}.
"""
from __future__ import annotations

from dataclasses import dataclass
from datetime import date, timedelta
from itertools import combinations

DAYS = ["Segunda", "Terça", "Quarta", "Quinta", "Sexta", "Sábado", "Domingo"]
DAY_SHORT = ["Seg", "Ter", "Qua", "Qui", "Sex", "Sáb", "Dom"]

WORK_DAYS = 5               # escala 5x2
MAX_CONSECUTIVE = 5         # o sexto dia seguido de trabalho não é permitido
MIN_INTERJORNADA_H = 11     # descanso mínimo entre duas jornadas (CLT, art. 66)
DEFAULT_SUNDAY_WEEKS = 3    # comércio: folga em domingo ao menos 1 vez a cada 3 semanas


@dataclass(frozen=True)
class Alert:
    level: str  # "warn" ou "info"
    text: str


def _warn(text: str) -> Alert:
    return Alert("warn", text)


def _info(text: str) -> Alert:
    return Alert("info", text)


# ------------------------------------------------------------------- horários
def to_min(t: str) -> int:
    h, m = t.split(":")[:2]
    return int(h) * 60 + int(m)


def fmt_time(t: str | None) -> str:
    return t[:5] if t else "—"


def period_minutes(a: str | None, b: str | None) -> int:
    if not a or not b:
        return 0
    return to_min(b) - to_min(a)


def shift_hours(e: dict) -> float:
    """Horas trabalhadas em um dia pelos períodos cadastrados."""
    total = (period_minutes(e["shift1_start"], e["shift1_end"])
             + period_minutes(e.get("shift2_start"), e.get("shift2_end")))
    return total / 60


def fmt_shifts(e: dict) -> str:
    text = f'{fmt_time(e["shift1_start"])}–{fmt_time(e["shift1_end"])}'
    if e.get("shift2_start") and e.get("shift2_end"):
        text += f' · {fmt_time(e["shift2_start"])}–{fmt_time(e["shift2_end"])}'
    return text


def week_monday(d: date) -> date:
    return d - timedelta(days=d.weekday())


def week_days(ref: date) -> list[date]:
    monday = week_monday(ref)
    return [monday + timedelta(days=i) for i in range(7)]


def fmt_day(d: date) -> str:
    return f"{DAY_SHORT[d.weekday()]} {d:%d/%m}"


def employee_alerts(e: dict) -> list[Alert]:
    """Conferências da jornada cadastrada (limites diários, intervalos e descanso)."""
    out: list[Alert] = []
    daily = shift_hours(e)
    weekly = daily * WORK_DAYS
    target = float(e.get("target_hours") or 0)
    if target and weekly < target - 0.01:
        out.append(_warn(f"O horário cadastrado fecha {weekly:g} h por semana, abaixo da meta de {target:g} h. "
                         "Ao gerar a escala, o app sugere o ajuste do horário."))
    elif target and weekly > target + 0.01:
        out.append(_warn(f"O horário cadastrado fecha {weekly:g} h por semana, acima da meta de {target:g} h."))
    if daily > 10:
        out.append(_warn(f"Jornada de {daily:g} h por dia passa do limite legal de 10 h (8 h normais + 2 h extras)."))
    if weekly > 44:
        out.append(_warn(f"{weekly:g} h por semana passam do limite constitucional de 44 h."))

    has2 = bool(e.get("shift2_start") and e.get("shift2_end"))
    if has2:
        gap = to_min(e["shift2_start"]) - to_min(e["shift1_end"])
        if gap <= 0:
            out.append(_warn("O período 2 começa antes do fim do período 1."))
        elif daily > 6 and gap < 60:
            out.append(_warn("Intervalo entre os períodos menor que 1 h; jornadas acima de 6 h exigem ao menos 1 h."))
        elif gap > 120:
            out.append(_warn("Intervalo entre os períodos maior que 2 h só é permitido com acordo escrito ou convenção coletiva."))
    elif daily > 6:
        out.append(_warn("Jornada contínua acima de 6 h exige intervalo mínimo de 1 h; cadastre dois períodos."))

    last_end = to_min(e["shift2_end"] if has2 else e["shift1_end"])
    rest = (24 * 60 - (last_end - to_min(e["shift1_start"]))) / 60
    if rest < MIN_INTERJORNADA_H:
        out.append(_warn(f"Descanso de {rest:g} h entre uma jornada e a seguinte; o mínimo legal é {MIN_INTERJORNADA_H} h."))
    return out


# ------------------------------------------------- ajuste de horário para a meta
@dataclass
class HourOption:
    key: str        # "later" | "break" | "earlier"
    label: str
    extra_min: int  # minutos acrescentados por dia de trabalho
    emp: dict       # funcionário com os horários já ajustados


def _hm(minutes: int) -> str:
    return f"{minutes // 60:02d}:{minutes % 60:02d}"


def below_target(e: dict) -> bool:
    """A jornada cadastrada (5 dias) fecha menos horas do que a meta semanal?"""
    target = float(e.get("target_hours") or 0)
    return bool(target) and shift_hours(e) * WORK_DAYS < target - 0.01


def hour_options(e: dict, work_days: int = WORK_DAYS) -> list[HourOption]:
    """Formas de completar a meta semanal acrescentando minutos a cada dia de trabalho.

    Só devolve opções que não criem nenhum alerta novo de jornada (limites diários e semanais,
    intervalo mínimo e descanso entre jornadas). Lista vazia = não há ajuste válido.
    """
    if not below_target(e) or shift_hours(e) <= 0:
        return []
    target_min = round(float(e["target_hours"]) * 60)
    daily = round(shift_hours(e) * 60)
    need = -(-(target_min - work_days * daily) // work_days)  # teto da divisão
    if need <= 0:
        return []
    old_warns = {a.text for a in employee_alerts(e) if a.level == "warn"}
    has2 = bool(e.get("shift2_start") and e.get("shift2_end"))
    cands: list[tuple[str, str, dict]] = []

    end_key = "shift2_end" if has2 else "shift1_end"
    end = to_min(e[end_key]) + need
    if end <= 23 * 60 + 59:
        cands.append(("later", f"Sair {need} min mais tarde", {**e, end_key: _hm(end)}))
    if has2:
        back = to_min(e["shift2_start"]) - need
        if back >= to_min(e["shift1_end"]) + 60:  # o intervalo continua com ao menos 1 h
            cands.append(("break", f"Voltar {need} min mais cedo do intervalo", {**e, "shift2_start": _hm(back)}))
    start = to_min(e["shift1_start"]) - need
    if start >= 0:
        cands.append(("earlier", f"Entrar {need} min mais cedo", {**e, "shift1_start": _hm(start)}))

    out = []
    for key, label, new in cands:
        new_warns = {a.text for a in employee_alerts(new) if a.level == "warn"}
        if new_warns <= old_warns:
            out.append(HourOption(key, label, need, new))
    return out


def plan_hour_adjustments(employees: list[dict]):
    """Separa quem está abaixo da meta em: (ajustáveis [(func, opções)], bloqueados [(func, motivo)])."""
    adjustable, blocked = [], []
    for e in employees:
        if not below_target(e):
            continue
        opts = hour_options(e)
        if opts:
            adjustable.append((e, opts))
        elif float(e["target_hours"]) > 44:
            blocked.append((e, f'a meta de {float(e["target_hours"]):g} h passa do limite de 44 h semanais'))
        else:
            blocked.append((e, "nenhum ajuste cabe nos limites de jornada diária, intervalo e descanso "
                               "entre jornadas; revise o cadastro"))
    return adjustable, blocked


# -------------------------------------------------------------------- feriados
def easter(year: int) -> date:
    """Domingo de Páscoa (algoritmo gregoriano de Meeus/Jones/Butcher)."""
    a, b, c = year % 19, year // 100, year % 100
    d, e = b // 4, b % 4
    f = (b + 8) // 25
    g = (b - f + 1) // 3
    h = (19 * a + b - d - g + 15) % 30
    i, k = c // 4, c % 4
    l = (32 + 2 * e + 2 * i - h - k) % 7
    m = (a + 11 * h + 22 * l) // 451
    month = (h + l - 7 * m + 114) // 31
    day = ((h + l - 7 * m + 114) % 31) + 1
    return date(year, month, day)


def national_holidays(year: int) -> list[tuple[date, str]]:
    """Feriados nacionais. Feriados estaduais e municipais devem ser cadastrados à mão."""
    fixed = [
        (1, 1, "Confraternização Universal"), (4, 21, "Tiradentes"), (5, 1, "Dia do Trabalho"),
        (9, 7, "Independência do Brasil"), (10, 12, "Nossa Senhora Aparecida"), (11, 2, "Finados"),
        (11, 15, "Proclamação da República"), (11, 20, "Consciência Negra"), (12, 25, "Natal"),
    ]
    items = [(date(year, m, d), name) for m, d, name in fixed]
    items.append((easter(year) - timedelta(days=2), "Sexta-feira Santa"))
    return sorted(items)


def is_open(d: date, open_days: set[int], holidays: dict) -> bool:
    """A loja funciona no dia? Feriado marcado como fechado sobrepõe o dia da semana."""
    h = holidays.get(d)
    if h is not None and not h["open"]:
        return False
    return d.weekday() in open_days


# ----------------------------------------------------------- sequências de dias
def long_runs(worked: set[date], min_len: int = MAX_CONSECUTIVE + 1) -> list[tuple[date, date]]:
    """Sequências de dias seguidos de trabalho com pelo menos `min_len` dias."""
    runs: list[list[date]] = []
    for d in sorted(worked):
        if runs and d - runs[-1][1] == timedelta(days=1):
            runs[-1][1] = d
        else:
            runs.append([d, d])
    return [(s, f) for s, f in runs if (f - s).days + 1 >= min_len]


def run_hits(worked: set[date], dates) -> bool:
    """Alguma sequência proibida (6+ dias) passa por uma das `dates`?"""
    runs = long_runs(worked)
    return any(s <= d <= f for s, f in runs for d in dates)


def sunday_streak(day_map: dict[date, int], sunday: date) -> int:
    """Quantos domingos seguidos (voltando a partir de `sunday`) a pessoa trabalhou."""
    n, d = 0, sunday
    while day_map.get(d) == 1:
        n += 1
        d -= timedelta(days=7)
    return n


# ------------------------------------------------------------------- conferência
def analyze_week(week: list[date], employees: list[dict], assign: dict, open_days: set[int],
                 holidays: dict, min_staff: int = 1,
                 sunday_weeks: int = DEFAULT_SUNDAY_WEEKS) -> list[Alert]:
    """Confere uma semana já escalada. `assign` deve incluir as semanas vizinhas."""
    week_set = set(week)
    scheduled = [e for e in employees if any(d in assign.get(e["id"], {}) for d in week)]
    if not scheduled:
        return []
    alerts: list[Alert] = []
    open_dates = [d for d in week if is_open(d, open_days, holidays)]
    expected = min(WORK_DAYS, len(open_dates))
    sunday = week[6]

    for e in scheduled:
        days = assign[e["id"]]
        worked = {d for d, w in days.items() if w == 1}
        n = len(worked & week_set)
        if n != expected:
            alerts.append(_warn(f'{e["name"]}: {n} dia(s) de trabalho na semana; o esperado é {expected}.'))
        for s, f in long_runs(worked):
            if any(s <= d <= f for d in week):
                alerts.append(_warn(f'{e["name"]}: {(f - s).days + 1} dias seguidos de trabalho '
                                    f'({s:%d/%m} a {f:%d/%m}); o máximo permitido é {MAX_CONSECUTIVE}.'))
        if sunday in worked:
            streak = sunday_streak(days, sunday)
            if streak >= sunday_weeks:
                alerts.append(_warn(f'{e["name"]}: {streak} domingos seguidos trabalhados; no comércio o descanso '
                                    f'deve cair no domingo ao menos 1 vez a cada {sunday_weeks} semanas.'))
        for a in employee_alerts(e):
            alerts.append(Alert(a.level, f'{e["name"]}: {a.text}'))

    stores: dict[str, list[dict]] = {}
    for e in scheduled:
        stores.setdefault(e["store"], []).append(e)
    for store, emps in stores.items():
        for d in open_dates:
            c = sum(1 for e in emps if assign[e["id"]].get(d) == 1)
            if c < min_staff:
                alerts.append(_warn(f"{store}: {fmt_day(d)} com {c} pessoa(s) escalada(s); "
                                    f"o mínimo configurado é {min_staff}."))

    for d in week:
        h = holidays.get(d)
        if h and h["open"] and d.weekday() in open_days:
            n = sum(1 for e in scheduled if assign[e["id"]].get(d) == 1)
            if n:
                alerts.append(_info(f'Feriado ({h["name"]}, {d:%d/%m}): {n} pessoa(s) escalada(s). '
                                    "Confirme se a convenção coletiva e a lei municipal permitem o trabalho."))
    return alerts


# ------------------------------------------------------------------------ geração
def generate_week(week: list[date], employees: list[dict], open_days: set[int], holidays: dict,
                  min_staff: int = 1, context: dict | None = None,
                  sunday_weeks: int = DEFAULT_SUNDAY_WEEKS):
    """Gera a escala 5x2 da semana.

    Para cada loja, escolhe as folgas de cada pessoa equilibrando a cobertura diária e
    respeitando, nesta ordem de prioridade: no máximo 5 dias seguidos (incluindo a
    semana anterior e a seguinte, se já escaladas), folga em domingo conforme o ciclo
    configurado e distribuição uniforme da equipe pelos dias.

    Retorna (escala, alertas), onde escala = {id: {data: 0|1}} para os 7 dias.
    """
    context = context or {}
    week_set = set(week)
    open_dates = [d for d in week if is_open(d, open_days, holidays)]
    need = min(WORK_DAYS, len(open_dates))
    off_n = len(open_dates) - need
    rotation = week[0].toordinal() // 7
    sunday = week[6]

    result: dict[int, dict[date, int]] = {}
    stores: dict[str, list[dict]] = {}
    for e in employees:
        stores.setdefault(e["store"], []).append(e)

    for emps in stores.values():
        coverage = {d: 0 for d in open_dates}
        for idx, e in enumerate(emps):
            ctx = context.get(e["id"], {})
            base = {d for d, w in ctx.items() if w == 1 and d not in week_set}
            prev_sundays = sunday_streak(ctx, sunday - timedelta(days=7))
            best, best_score = None, None
            for off in combinations(open_dates, off_n):
                work = [d for d in open_dates if d not in off]
                score = 0.0
                if run_hits(base | set(work), week):
                    score += 100_000
                if sunday in work:
                    score += 20 * prev_sundays
                    if prev_sundays >= sunday_weeks - 1:
                        score += 5_000
                score += 10 * sum(2 * coverage[d] + 1 for d in work)
                if off_n == 2 and (off[1] - off[0]).days == 1:
                    score -= 3  # prefere folgas seguidas quando a cobertura empata
                first = off[0].weekday() if off else 0
                score += ((first - (idx * 2 + rotation)) % 7) * 0.01  # alterna entre semanas
                if best_score is None or score < best_score:
                    best, best_score = work, score
            for d in best:
                coverage[d] += 1
            result[e["id"]] = {d: (1 if d in best else 0) for d in week}

    merged = {e["id"]: {**context.get(e["id"], {}), **result.get(e["id"], {})} for e in employees}
    alerts = analyze_week(week, employees, merged, open_days, holidays, min_staff, sunday_weeks)
    return result, alerts


# ---------------------------------------------------------------------- trocas
@dataclass
class SwapPlan:
    ok: bool
    message: str
    changes: list  # (id_funcionário, data ISO, novo valor)


def plan_swap(a_id: int, b_id: int, day_x: date, week: list[date], assign: dict,
              employees: list[dict], comp_day: date | None = None) -> SwapPlan:
    """Troca de folga entre dois colegas da mesma loja.

    Em `day_x` um está de folga e o outro trabalha. Quem folgava passa a trabalhar nesse
    dia e compensa folgando em outro dia (`comp_day`, ou o mais próximo que for válido),
    enquanto o colega faz o inverso. Assim os dois continuam com 5 dias de trabalho.
    """
    by_id = {e["id"]: e for e in employees}
    a, b = by_id.get(a_id), by_id.get(b_id)
    if a is None or b is None or a_id == b_id:
        return SwapPlan(False, "Selecione dois funcionários diferentes.", [])
    if a["store"] != b["store"]:
        return SwapPlan(False, "A troca só pode ocorrer entre funcionários da mesma loja.", [])
    wa, wb = assign.get(a_id, {}).get(day_x), assign.get(b_id, {}).get(day_x)
    if wa is None or wb is None:
        return SwapPlan(False, "Gere a escala da semana antes de realizar trocas.", [])
    if wa == wb:
        return SwapPlan(False, f"Em {fmt_day(day_x)} um dos dois precisa estar de folga e o outro trabalhando.", [])

    p, q = (a, b) if wa == 0 else (b, a)  # p folga em X, q trabalha em X
    if comp_day is not None:
        candidates = [comp_day]
    else:
        candidates = sorted((d for d in week if d != day_x), key=lambda d: (abs((d - day_x).days), d))

    last_reason = ("Não encontrei um dia de compensação que mantenha cinco dias de trabalho "
                   "e evite seis dias seguidos.")
    run_reason = None  # motivo mais informativo: a troca existiria, mas criaria 6 dias seguidos
    for y in candidates:
        if y == day_x:
            last_reason = "O dia de compensação deve ser diferente do dia da troca."
            continue
        if assign[p["id"]].get(y) != 1 or assign[q["id"]].get(y) != 0:
            last_reason = (f'Para compensar em {fmt_day(y)}, {p["name"]} precisa estar trabalhando '
                           f'e {q["name"]} de folga nesse dia.')
            continue
        new_p = {**assign[p["id"]], day_x: 1, y: 0}
        new_q = {**assign[q["id"]], day_x: 0, y: 1}
        wp = {d for d, w in new_p.items() if w == 1}
        wq = {d for d, w in new_q.items() if w == 1}
        if run_hits(wp, [day_x, y]) or run_hits(wq, [day_x, y]):
            run_reason = run_reason or (f"Trocar {fmt_day(day_x)} com {fmt_day(y)} criaria seis ou mais dias "
                                        "seguidos de trabalho para um dos dois.")
            continue
        changes = [(p["id"], day_x.isoformat(), 1), (p["id"], y.isoformat(), 0),
                   (q["id"], day_x.isoformat(), 0), (q["id"], y.isoformat(), 1)]
        msg = (f'{p["name"]} passa a trabalhar em {fmt_day(day_x)} e folga em {fmt_day(y)}; '
               f'{q["name"]} faz o inverso.')
        return SwapPlan(True, msg, changes)
    return SwapPlan(False, run_reason or last_reason, [])
