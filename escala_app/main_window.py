"""Janela principal: navegação lateral e as páginas do aplicativo."""
from __future__ import annotations

import sys
from datetime import date, timedelta

from PySide6.QtCore import QDate, QSize, Qt, QTimer
from PySide6.QtGui import QColor
from PySide6.QtWidgets import (QAbstractItemView, QApplication, QButtonGroup, QComboBox, QDateEdit,
                               QFileDialog, QFrame, QGridLayout, QHBoxLayout, QHeaderView, QLabel,
                               QLineEdit, QMainWindow, QMessageBox, QPushButton, QSpinBox,
                               QStackedWidget, QTableWidget, QTableWidgetItem, QVBoxLayout, QWidget)

from . import database as dbm
from .dialogs import EmployeeDialog, HolidayDialog, HoursAdjustDialog
from .pdf_export import export_week_pdf
from .rules import (DAYS, DAY_SHORT, analyze_week, fmt_shifts, generate_week, is_open,
                    national_holidays, plan_hour_adjustments, plan_swap, shift_hours, week_days)
from .theme import PALETTE as P
from .theme import apply_theme, brand_icon, nav_icon
from .widgets import (ROLE_EMP, ROLE_EXTRA, ROLE_LINE, ROLE_STATE, ROLE_TONE, AlertsPanel,
                      DayDelegate, EmployeeDelegate, StatCard)

NAV = [("Painel", "dashboard"), ("Equipe", "people"), ("Escala semanal", "calendar"),
       ("Feriados", "flag"), ("Configurações", "gear")]
MONTHS = ["", "jan", "fev", "mar", "abr", "mai", "jun", "jul", "ago", "set", "out", "nov", "dez"]


def make_card() -> QFrame:
    card = QFrame()
    card.setObjectName("card")
    return card


def labeled(text: str, widget: QWidget) -> QVBoxLayout:
    box = QVBoxLayout()
    box.setSpacing(4)
    lab = QLabel(text)
    lab.setObjectName("fieldLabel")
    box.addWidget(lab)
    box.addWidget(widget)
    return box


def _employee_tuple(e: dict) -> tuple:
    """Funcionário -> tupla na ordem esperada por database.update_employee."""
    return (e["name"], e["role"], e["store"], e["shift1_start"], e["shift1_end"],
            e.get("shift2_start") or "", e.get("shift2_end") or "", int(round(e["target_hours"])))


def pointer(button: QPushButton) -> QPushButton:
    button.setCursor(Qt.CursorShape.PointingHandCursor)
    return button


class MainWindow(QMainWindow):
    def __init__(self):
        super().__init__()
        self.setWindowTitle("Escala • Gestão inteligente de jornadas")
        self.resize(1360, 860)
        self.setMinimumSize(1120, 720)
        root = QWidget()
        root.setObjectName("root")
        self.setCentralWidget(root)
        row = QHBoxLayout(root)
        row.setContentsMargins(0, 0, 0, 0)
        row.setSpacing(0)
        row.addWidget(self._build_sidebar())
        self.pages = QStackedWidget()
        row.addWidget(self.pages, 1)

        self._emps_cache: list[dict] = []
        self._build_dashboard()
        self._build_employees()
        self._build_schedule()
        self._build_holidays()
        self._build_settings()

        self.toast_label = QLabel(root)
        self.toast_label.hide()
        self._toast_timer = QTimer(self)
        self._toast_timer.setSingleShot(True)
        self._toast_timer.timeout.connect(self.toast_label.hide)
        self.go(0)

    # --------------------------------------------------------------- estrutura
    def _build_sidebar(self) -> QFrame:
        bar = QFrame()
        bar.setObjectName("sidebar")
        bar.setFixedWidth(252)
        v = QVBoxLayout(bar)
        v.setContentsMargins(18, 26, 18, 20)
        v.setSpacing(6)

        brand = QHBoxLayout()
        mark = QLabel("E")
        mark.setObjectName("brandMark")
        mark.setFixedSize(46, 46)
        mark.setAlignment(Qt.AlignmentFlag.AlignCenter)
        names = QVBoxLayout()
        names.setSpacing(0)
        n = QLabel("Escala")
        n.setObjectName("brandName")
        t = QLabel("Gestão de jornadas")
        t.setObjectName("brandTag")
        names.addWidget(n)
        names.addWidget(t)
        brand.addWidget(mark)
        brand.addSpacing(10)
        brand.addLayout(names)
        brand.addStretch()
        v.addLayout(brand)
        v.addSpacing(28)

        section = QLabel("MENU")
        section.setObjectName("navSection")
        v.addWidget(section)
        self.nav_group = QButtonGroup(self)
        self.nav_group.setExclusive(True)
        self.nav_buttons: list[QPushButton] = []
        for i, (text, kind) in enumerate(NAV):
            b = pointer(QPushButton("  " + text))
            b.setObjectName("nav")
            b.setCheckable(True)
            b.setIcon(nav_icon(kind))
            b.setIconSize(QSize(20, 20))
            b.clicked.connect(lambda _=False, i=i: self.go(i))
            self.nav_group.addButton(b)
            v.addWidget(b)
            self.nav_buttons.append(b)
        v.addStretch()
        foot = QLabel("Escala 5×2 · versão 2.0")
        foot.setObjectName("navFooter")
        v.addWidget(foot)
        return bar

    def _page(self, title: str, subtitle: str):
        page = QWidget()
        v = QVBoxLayout(page)
        v.setContentsMargins(34, 30, 34, 24)
        v.setSpacing(18)
        head = QHBoxLayout()
        texts = QVBoxLayout()
        texts.setSpacing(2)
        t = QLabel(title)
        t.setObjectName("pageTitle")
        s = QLabel(subtitle)
        s.setObjectName("pageSubtitle")
        texts.addWidget(t)
        texts.addWidget(s)
        head.addLayout(texts, 1)
        actions = QHBoxLayout()
        actions.setSpacing(10)
        head.addLayout(actions)
        v.addLayout(head)
        self.pages.addWidget(page)
        return v, actions

    def go(self, i: int) -> None:
        self.nav_buttons[i].setChecked(True)
        self.pages.setCurrentIndex(i)
        (self.refresh_dashboard, self.refresh_employees, self.refresh_schedule,
         self.refresh_holidays, self.load_settings)[i]()

    # ------------------------------------------------------------------- toast
    def toast(self, text: str, kind: str = "ok") -> None:
        bg = {"ok": "#065f46", "warn": "#92400e", "error": "#9f1239"}.get(kind, "#1e1b4b")
        self.toast_label.setText(text)
        self.toast_label.setStyleSheet(f"background: {bg}; color: white; border-radius: 12px; "
                                       "padding: 12px 20px; font-weight: 600;")
        self.toast_label.adjustSize()
        self._place_toast()
        self.toast_label.show()
        self.toast_label.raise_()
        self._toast_timer.start(4200)

    def _place_toast(self) -> None:
        if hasattr(self, "toast_label"):
            root = self.centralWidget()
            t = self.toast_label
            t.move(max(root.width() - t.width() - 30, 0), max(root.height() - t.height() - 26, 0))

    def resizeEvent(self, event):
        super().resizeEvent(event)
        self._place_toast()

    # ------------------------------------------------------------ dados da semana
    def _week_data(self, week: list[date]) -> dict:
        s = dbm.get_settings()
        emps = dbm.list_employees()
        open_days = set(s["open_days"])
        hol = dbm.holidays_between(week[0], week[-1])
        start = week[0] - timedelta(days=7 * s["sunday_weeks"])
        end = week[-1] + timedelta(days=7)
        assign = dbm.assignments_between(start, end)
        has = any(d in m for m in assign.values() for d in week)
        alerts = analyze_week(week, emps, assign, open_days, hol, s["min_staff"], s["sunday_weeks"])
        return {"settings": s, "emps": emps, "open_days": open_days, "holidays": hol,
                "assign": assign, "has": has, "alerts": alerts}

    # ------------------------------------------------------------------ painel
    def _build_dashboard(self) -> None:
        v, _ = self._page("Painel", "Visão geral da sua operação")
        hero = QFrame()
        hero.setObjectName("hero")
        hv = QHBoxLayout(hero)
        hv.setContentsMargins(34, 28, 34, 28)
        texts = QVBoxLayout()
        self.hero_title = QLabel("Sua equipe organizada em poucos cliques")
        self.hero_title.setObjectName("heroTitle")
        self.hero_text = QLabel("")
        self.hero_text.setObjectName("heroText")
        self.hero_text.setWordWrap(True)
        texts.addWidget(self.hero_title)
        texts.addWidget(self.hero_text)
        hv.addLayout(texts, 1)
        buttons = QVBoxLayout()
        buttons.setSpacing(10)
        gen = pointer(QPushButton("Gerar escala da semana"))
        gen.setObjectName("heroBtn")
        gen.clicked.connect(self.dashboard_generate)
        new = pointer(QPushButton("Novo funcionário"))
        new.setObjectName("heroGhost")
        new.clicked.connect(self.add_employee)
        buttons.addWidget(gen)
        buttons.addWidget(new)
        hv.addLayout(buttons)
        v.addWidget(hero)

        cards = QHBoxLayout()
        cards.setSpacing(16)
        self.stat_team = StatCard("people", "#7c3aed", "#ede9fe", "Equipe ativa")
        self.stat_stores = StatCard("store", "#0ea5e9", "#e0f2fe", "Lojas")
        self.stat_week = StatCard("calendar", "#10b981", "#d1fae5", "Escala da semana")
        self.stat_alerts = StatCard("alert", "#f59e0b", "#fef3c7", "Pontos de atenção")
        for c in (self.stat_team, self.stat_stores, self.stat_week, self.stat_alerts):
            cards.addWidget(c)
        v.addLayout(cards)

        box = make_card()
        bv = QVBoxLayout(box)
        bv.setContentsMargins(24, 20, 24, 20)
        bv.setSpacing(12)
        title = QLabel("Atenção nesta semana")
        title.setObjectName("cardTitle")
        self.dash_alerts = AlertsPanel()
        bv.addWidget(title)
        bv.addWidget(self.dash_alerts, 1)
        v.addWidget(box, 1)

    def refresh_dashboard(self) -> None:
        week = week_days(date.today())
        data = self._week_data(week)
        emps = data["emps"]
        warns = [a for a in data["alerts"] if a.level == "warn"]
        self.hero_text.setText(f"Semana de {week[0]:%d/%m} a {week[-1]:%d/%m}. "
                               "Gere a escala 5×2, confira folgas e faça trocas com segurança.")
        self.stat_team.set(str(len(emps)), "funcionário(s) cadastrado(s)")
        self.stat_stores.set(str(len({e["store"] for e in emps})), "unidade(s) com equipe")
        self.stat_week.set("Gerada" if data["has"] else "Pendente",
                           f"{week[0]:%d/%m} a {week[-1]:%d/%m}")
        self.stat_alerts.set(str(len(warns)), "a conferir" if warns else "tudo em ordem")
        if not emps:
            self.dash_alerts.set_alerts([], "Cadastre sua equipe em “Equipe” para começar.", "info")
        elif not data["has"]:
            self.dash_alerts.set_alerts([], "A escala desta semana ainda não foi gerada. "
                                        "Use o botão “Gerar escala da semana”.", "info")
        else:
            self.dash_alerts.set_alerts(data["alerts"], "Tudo certo: nenhuma pendência nesta semana.")

    def dashboard_generate(self) -> None:
        self.week_date.setDate(QDate.currentDate())
        self.go(2)
        self.generate_schedule()

    # ------------------------------------------------------------------ equipe
    def _build_employees(self) -> None:
        v, actions = self._page("Equipe", "Cadastre quem trabalha em cada loja e os períodos de cada pessoa")
        add = pointer(QPushButton("+  Novo funcionário"))
        add.clicked.connect(self.add_employee)
        actions.addWidget(add)

        box = make_card()
        bv = QVBoxLayout(box)
        bv.setContentsMargins(22, 20, 22, 20)
        bv.setSpacing(14)
        top = QHBoxLayout()
        top.setSpacing(10)
        self.emp_search = QLineEdit()
        self.emp_search.setPlaceholderText("Buscar por nome, função ou loja…")
        self.emp_search.setClearButtonEnabled(True)
        self.emp_search.textChanged.connect(self.refresh_employees)
        self.emp_count = QLabel("")
        self.emp_count.setObjectName("muted")
        edit = pointer(QPushButton("Editar"))
        edit.setObjectName("secondary")
        edit.clicked.connect(self.edit_employee)
        delete = pointer(QPushButton("Excluir"))
        delete.setObjectName("danger")
        delete.clicked.connect(self.delete_employee)
        top.addWidget(self.emp_search, 1)
        top.addWidget(self.emp_count)
        top.addWidget(edit)
        top.addWidget(delete)
        bv.addLayout(top)

        self.emp_table = QTableWidget(0, 1)
        self.emp_table.setHorizontalHeaderLabels(["Funcionário"])
        self.emp_table.horizontalHeader().setSectionResizeMode(QHeaderView.ResizeMode.Stretch)
        self.emp_table.horizontalHeader().setDefaultAlignment(Qt.AlignmentFlag.AlignLeft | Qt.AlignmentFlag.AlignVCenter)
        self.emp_table.verticalHeader().setVisible(False)
        self.emp_table.verticalHeader().setDefaultSectionSize(88)
        self.emp_table.setShowGrid(False)
        self.emp_table.setMouseTracking(True)
        self.emp_table.setSelectionBehavior(QAbstractItemView.SelectionBehavior.SelectRows)
        self.emp_table.setSelectionMode(QAbstractItemView.SelectionMode.SingleSelection)
        self.emp_table.setEditTriggers(QAbstractItemView.EditTrigger.NoEditTriggers)
        self.emp_table.setItemDelegate(EmployeeDelegate(self.emp_table, "list"))
        self.emp_table.doubleClicked.connect(lambda _=None: self.edit_employee())
        bv.addWidget(self.emp_table, 1)
        self.emp_empty = QLabel("Nenhum funcionário encontrado.\nClique em “Novo funcionário” para começar.")
        self.emp_empty.setObjectName("empty")
        self.emp_empty.setAlignment(Qt.AlignmentFlag.AlignCenter)
        bv.addWidget(self.emp_empty)
        v.addWidget(box, 1)
        note = QLabel("O horário cadastrado vale para cada dia de trabalho. O app compara 5 dias × horas "
                      "diárias com a meta semanal de cada pessoa e avisa quando não fecham.")
        note.setObjectName("hint")
        note.setWordWrap(True)
        v.addWidget(note)

    def refresh_employees(self) -> None:
        q = self.emp_search.text().strip().lower()
        rows = [e for e in dbm.list_employees()
                if q in f'{e["name"]} {e["role"]} {e["store"]}'.lower()]
        self.emp_table.setRowCount(len(rows))
        for r, e in enumerate(rows):
            daily = shift_hours(e)
            weekly = daily * 5
            item = QTableWidgetItem()
            item.setData(ROLE_EMP, e)
            item.setData(ROLE_LINE, fmt_shifts(e))
            item.setData(ROLE_EXTRA, f'{daily:g} h/dia · {weekly:g} h/semana (meta {e["target_hours"]:g} h)')
            item.setData(ROLE_TONE, "ok" if abs(weekly - e["target_hours"]) < 0.01 else "warn")
            self.emp_table.setItem(r, 0, item)
        self.emp_count.setText(f"{len(rows)} pessoa(s)")
        self.emp_empty.setVisible(not rows)
        self.emp_table.setVisible(bool(rows))

    def selected_employee(self) -> dict | None:
        item = self.emp_table.item(self.emp_table.currentRow(), 0) if self.emp_table.currentRow() >= 0 else None
        return item.data(ROLE_EMP) if item else None

    def _dialog_options(self) -> dict:
        emps = dbm.list_employees()
        return {"stores": [e["store"] for e in emps], "roles": [e["role"] for e in emps]}

    def add_employee(self) -> None:
        d = EmployeeDialog(self, **self._dialog_options())
        if d.exec():
            dbm.insert_employee(d.result_data)
            self.toast("Funcionário cadastrado")
            self._refresh_current()

    def edit_employee(self) -> None:
        e = self.selected_employee()
        if not e:
            QMessageBox.information(self, "Selecione", "Selecione um funcionário na lista.")
            return
        d = EmployeeDialog(self, e, **self._dialog_options())
        if d.exec():
            dbm.update_employee(e["id"], d.result_data)
            self.toast("Dados atualizados")
            self._refresh_current()

    def delete_employee(self) -> None:
        e = self.selected_employee()
        if not e:
            QMessageBox.information(self, "Selecione", "Selecione um funcionário na lista.")
            return
        ask = QMessageBox.question(self, "Confirmar exclusão",
                                   f'Excluir {e["name"]}? A escala dessa pessoa também será removida.')
        if ask == QMessageBox.StandardButton.Yes:
            dbm.deactivate_employee(e["id"])
            self.toast("Funcionário removido")
            self._refresh_current()

    def _refresh_current(self) -> None:
        self.go(self.pages.currentIndex())

    # ------------------------------------------------------------------ escala
    def _build_schedule(self) -> None:
        v, actions = self._page("Escala semanal", "Gere a escala 5×2, confira as folgas e faça trocas")
        pdf = pointer(QPushButton("Exportar PDF"))
        pdf.setObjectName("secondary")
        pdf.clicked.connect(self.export_pdf)
        gen = pointer(QPushButton("Gerar escala"))
        gen.clicked.connect(self.generate_schedule)
        actions.addWidget(pdf)
        actions.addWidget(gen)

        bar = make_card()
        bh = QHBoxLayout(bar)
        bh.setContentsMargins(18, 12, 18, 12)
        bh.setSpacing(10)
        prev = pointer(QPushButton("◀"))
        prev.setObjectName("iconBtn")
        nxt = pointer(QPushButton("▶"))
        nxt.setObjectName("iconBtn")
        today = pointer(QPushButton("Hoje"))
        today.setObjectName("secondary")
        self.week_date = QDateEdit(QDate.currentDate())
        self.week_date.setCalendarPopup(True)
        self.week_date.setDisplayFormat("dd/MM/yyyy")
        self.week_label = QLabel("")
        self.week_label.setObjectName("cardTitle")
        self.store_filter = QComboBox()
        self.store_filter.addItem("Todas as lojas")
        self.store_filter.setMinimumWidth(190)
        prev.clicked.connect(lambda: self.week_date.setDate(self.week_date.date().addDays(-7)))
        nxt.clicked.connect(lambda: self.week_date.setDate(self.week_date.date().addDays(7)))
        today.clicked.connect(lambda: self.week_date.setDate(QDate.currentDate()))
        self.week_date.dateChanged.connect(lambda _=None: self.refresh_schedule())
        self.store_filter.currentIndexChanged.connect(lambda _=None: self.refresh_schedule())
        for w in (prev, self.week_date, nxt, today):
            bh.addWidget(w)
        bh.addSpacing(14)
        bh.addWidget(self.week_label)
        bh.addStretch()
        bh.addWidget(self.store_filter)
        v.addWidget(bar)

        table_card = make_card()
        tv = QVBoxLayout(table_card)
        tv.setContentsMargins(16, 14, 16, 14)
        self.schedule_table = QTableWidget(0, 8)
        t = self.schedule_table
        t.horizontalHeader().setSectionResizeMode(QHeaderView.ResizeMode.Stretch)
        t.horizontalHeader().setSectionResizeMode(0, QHeaderView.ResizeMode.Fixed)
        t.setColumnWidth(0, 300)
        t.horizontalHeader().setMinimumHeight(64)
        t.horizontalHeader().setDefaultAlignment(Qt.AlignmentFlag.AlignCenter)
        t.verticalHeader().setVisible(False)
        t.verticalHeader().setDefaultSectionSize(80)
        t.setShowGrid(False)
        t.setEditTriggers(QAbstractItemView.EditTrigger.NoEditTriggers)
        t.setSelectionMode(QAbstractItemView.SelectionMode.NoSelection)
        t.setFocusPolicy(Qt.FocusPolicy.NoFocus)
        t.setItemDelegate(DayDelegate(t))
        t.setItemDelegateForColumn(0, EmployeeDelegate(t, "week"))
        tv.addWidget(t)
        v.addWidget(table_card, 1)

        bottom = QHBoxLayout()
        bottom.setSpacing(16)
        swap_card = make_card()
        sv = QVBoxLayout(swap_card)
        sv.setContentsMargins(22, 18, 22, 18)
        sv.setSpacing(10)
        st = QLabel("Trocar folga entre colegas")
        st.setObjectName("cardTitle")
        sd = QLabel("Um colega assume o dia e compensa em outro, mantendo 5 dias de trabalho para os dois.")
        sd.setObjectName("muted")
        sd.setWordWrap(True)
        self.swap_a, self.swap_b = QComboBox(), QComboBox()
        self.swap_day, self.swap_comp = QComboBox(), QComboBox()
        self.swap_a.currentIndexChanged.connect(lambda _=None: self._sync_swap_b())
        grid = QGridLayout()
        grid.setHorizontalSpacing(12)
        grid.setVerticalSpacing(8)
        grid.addLayout(labeled("Funcionário A", self.swap_a), 0, 0)
        grid.addLayout(labeled("Funcionário B (mesma loja)", self.swap_b), 0, 1)
        grid.addLayout(labeled("Dia da troca", self.swap_day), 1, 0)
        grid.addLayout(labeled("Dia de compensação", self.swap_comp), 1, 1)
        apply = pointer(QPushButton("Aplicar troca"))
        apply.clicked.connect(self.apply_swap)
        sv.addWidget(st)
        sv.addWidget(sd)
        sv.addLayout(grid)
        sv.addWidget(apply, 0, Qt.AlignmentFlag.AlignRight)
        bottom.addWidget(swap_card, 3)

        alert_card = make_card()
        av = QVBoxLayout(alert_card)
        av.setContentsMargins(22, 18, 22, 18)
        av.setSpacing(10)
        at = QLabel("Conferências da semana")
        at.setObjectName("cardTitle")
        self.sched_alerts = AlertsPanel()
        av.addWidget(at)
        av.addWidget(self.sched_alerts, 1)
        bottom.addWidget(alert_card, 2)
        bottom_wrap = QWidget()
        bottom_wrap.setLayout(bottom)
        bottom_wrap.setFixedHeight(252)
        v.addWidget(bottom_wrap)

    def current_week(self) -> list[date]:
        return week_days(self.week_date.date().toPython())

    def refresh_schedule(self) -> None:
        week = self.current_week()
        data = self._week_data(week)
        emps, assign, hol, open_days = data["emps"], data["assign"], data["holidays"], data["open_days"]
        self._emps_cache = emps
        self.week_label.setText(f"{week[0]:%d} {MONTHS[week[0].month]} – {week[-1]:%d} {MONTHS[week[-1].month]} {week[-1]:%Y}")

        current = self.store_filter.currentText()
        self.store_filter.blockSignals(True)
        self.store_filter.clear()
        self.store_filter.addItem("Todas as lojas")
        self.store_filter.addItems(sorted({e["store"] for e in emps}))
        self.store_filter.setCurrentIndex(max(self.store_filter.findText(current), 0))
        self.store_filter.blockSignals(False)
        shown = [e for e in emps if self.store_filter.currentIndex() <= 0
                 or e["store"] == self.store_filter.currentText()]

        t = self.schedule_table
        labels = ["Funcionário"]
        for d in week:
            text = f"{DAY_SHORT[d.weekday()].upper()}\n{d:%d/%m}"
            if d in hol:
                text += "\nFeriado"
            labels.append(text)
        t.setHorizontalHeaderLabels(labels)
        t.setRowCount(len(shown))
        for r, e in enumerate(shown):
            days = assign.get(e["id"], {})
            has = any(d in days for d in week)
            hours = sum(1 for d in week if days.get(d) == 1) * shift_hours(e)
            item = QTableWidgetItem()
            item.setData(ROLE_EMP, e)
            if has:
                item.setData(ROLE_EXTRA, f'{hours:g} h na semana · meta {e["target_hours"]:g} h')
                item.setData(ROLE_TONE, "ok" if abs(hours - e["target_hours"]) < 0.01 else "warn")
            else:
                item.setData(ROLE_EXTRA, "Escala não gerada")
                item.setData(ROLE_TONE, "muted")
            t.setItem(r, 0, item)
            for i, d in enumerate(week):
                cell = QTableWidgetItem()
                if not is_open(d, open_days, hol):
                    state = "closed"
                    text = hol[d]["name"] if d in hol and not hol[d]["open"] else "Fechado"
                else:
                    w = days.get(d)
                    state, text = (("none", "—") if w is None
                                   else (("work", "Trabalho") if w == 1 else ("off", "Folga")))
                cell.setData(ROLE_STATE, state)
                cell.setData(ROLE_EXTRA, text)
                t.setItem(r, i + 1, cell)

        if not emps:
            self.sched_alerts.set_alerts([], "Cadastre funcionários para gerar a escala.", "info")
        elif not data["has"]:
            self.sched_alerts.set_alerts([], "Nenhuma escala gerada para esta semana. "
                                         "Clique em “Gerar escala”.", "info")
        else:
            self.sched_alerts.set_alerts(data["alerts"], "Tudo certo: nenhuma pendência nesta semana.")

        self.swap_a.blockSignals(True)
        keep = self.swap_a.currentData()
        self.swap_a.clear()
        for e in emps:
            self.swap_a.addItem(f'{e["name"]} · {e["store"]}', e["id"])
        idx = self.swap_a.findData(keep)
        self.swap_a.setCurrentIndex(max(idx, 0))
        self.swap_a.blockSignals(False)
        self._sync_swap_b()
        self.swap_day.clear()
        self.swap_comp.clear()
        self.swap_comp.addItem("Automática (recomendado)", None)
        for d in week:
            label = f"{DAY_SHORT[d.weekday()]} {d:%d/%m}"
            self.swap_day.addItem(label, d.isoformat())
            self.swap_comp.addItem(label, d.isoformat())

    def _sync_swap_b(self) -> None:
        a_id = self.swap_a.currentData()
        store = next((e["store"] for e in self._emps_cache if e["id"] == a_id), None)
        self.swap_b.clear()
        for e in self._emps_cache:
            if e["id"] != a_id and e["store"] == store:
                self.swap_b.addItem(e["name"], e["id"])

    def generate_schedule(self) -> None:
        week = self.current_week()
        data = self._week_data(week)
        s = data["settings"]
        if len(s["open_days"]) < 5:
            QMessageBox.warning(self, "Dias insuficientes",
                                "Para uma escala 5×2, a loja precisa abrir em pelo menos cinco dias.")
            return
        if not data["emps"]:
            QMessageBox.information(self, "Equipe vazia", "Cadastre funcionários antes de gerar a escala.")
            return
        adjustable, blocked = plan_hour_adjustments(data["emps"])
        if blocked:
            lines = "\n".join(f'• {e["name"]}: {reason}' for e, reason in blocked)
            QMessageBox.warning(self, "Jornada abaixo da meta",
                                "A escala não pode ser gerada com jornada menor que a meta semanal. Estes "
                                "funcionários não conseguem completá-la dentro dos limites legais:\n\n"
                                + lines + "\n\nRevise o cadastro em “Equipe” e tente novamente.")
            return
        if data["has"]:
            ask = QMessageBox.question(self, "Substituir escala?",
                                       "Já existe uma escala para esta semana. Gerar de novo vai substituir "
                                       "as trocas feitas manualmente. Deseja continuar?")
            if ask != QMessageBox.StandardButton.Yes:
                return
        if adjustable:
            dlg = HoursAdjustDialog(self, adjustable)
            if not dlg.exec():
                return
            for emp_id, option in dlg.choices.items():
                dbm.update_employee(emp_id, _employee_tuple(option.emp))
            data = self._week_data(week)
            s = data["settings"]
        result, alerts = generate_week(week, data["emps"], data["open_days"], data["holidays"],
                                       s["min_staff"], data["assign"], s["sunday_weeks"])
        rows = [(eid, d.isoformat(), w) for eid, m in result.items() for d, w in m.items()]
        dbm.replace_assignments(week[0], week[-1], rows)
        self.refresh_schedule()
        n = sum(1 for a in alerts if a.level == "warn")
        if n:
            self.toast(f"Escala gerada · {n} ponto(s) de atenção", "warn")
        else:
            self.toast("Escala gerada com sucesso")

    def apply_swap(self) -> None:
        a, b = self.swap_a.currentData(), self.swap_b.currentData()
        day_iso, comp_iso = self.swap_day.currentData(), self.swap_comp.currentData()
        if a is None or b is None or not day_iso:
            QMessageBox.warning(self, "Troca inválida",
                                "Escolha dois colegas da mesma loja e o dia da troca.")
            return
        week = self.current_week()
        data = self._week_data(week)
        plan = plan_swap(a, b, date.fromisoformat(day_iso), week, data["assign"], data["emps"],
                         date.fromisoformat(comp_iso) if comp_iso else None)
        if not plan.ok:
            QMessageBox.warning(self, "Troca bloqueada", plan.message)
            return
        dbm.update_assignments(plan.changes)
        self.refresh_schedule()
        self.toast(plan.message)

    def export_pdf(self) -> None:
        week = self.current_week()
        data = self._week_data(week)
        if not data["has"]:
            QMessageBox.warning(self, "Sem escala", "Gere a escala antes de exportar.")
            return
        path, _ = QFileDialog.getSaveFileName(self, "Exportar escala em PDF",
                                              f"escala_{week[0].isoformat()}.pdf", "PDF (*.pdf)")
        if not path:
            return
        try:
            export_week_pdf(path, week, data["emps"], data["assign"], data["holidays"], data["open_days"])
        except Exception as ex:  # noqa: BLE001 - mostramos o erro ao usuário
            QMessageBox.critical(self, "Erro ao exportar", str(ex))
            return
        self.toast("PDF exportado com sucesso")

    # ----------------------------------------------------------------- feriados
    def _build_holidays(self) -> None:
        v, actions = self._page("Feriados", "Feriados nacionais podem ser importados; estaduais e municipais "
                                            "devem ser adicionados manualmente")
        add = pointer(QPushButton("+  Adicionar feriado"))
        add.clicked.connect(self.add_holiday)
        actions.addWidget(add)

        box = make_card()
        bv = QVBoxLayout(box)
        bv.setContentsMargins(22, 20, 22, 20)
        bv.setSpacing(14)
        top = QHBoxLayout()
        top.setSpacing(10)
        self.hol_year = QSpinBox()
        self.hol_year.setRange(2020, 2100)
        self.hol_year.setValue(date.today().year)
        self.hol_year.valueChanged.connect(lambda _=None: self.refresh_holidays())
        imp = pointer(QPushButton("Importar feriados nacionais"))
        imp.setObjectName("secondary")
        imp.clicked.connect(self.import_holidays)
        toggle = pointer(QPushButton("Alternar funcionamento"))
        toggle.setObjectName("secondary")
        toggle.clicked.connect(self.toggle_holiday)
        remove = pointer(QPushButton("Remover"))
        remove.setObjectName("danger")
        remove.clicked.connect(self.remove_holiday)
        lab = QLabel("Ano")
        lab.setObjectName("fieldLabel")
        top.addWidget(lab)
        top.addWidget(self.hol_year)
        top.addWidget(imp)
        top.addStretch()
        top.addWidget(toggle)
        top.addWidget(remove)
        bv.addLayout(top)
        self.hol_table = QTableWidget(0, 3)
        h = self.hol_table
        h.setHorizontalHeaderLabels(["Data", "Feriado", "Funcionamento da loja"])
        h.horizontalHeader().setSectionResizeMode(QHeaderView.ResizeMode.Stretch)
        h.horizontalHeader().setSectionResizeMode(0, QHeaderView.ResizeMode.ResizeToContents)
        h.verticalHeader().setVisible(False)
        h.verticalHeader().setDefaultSectionSize(48)
        h.setShowGrid(False)
        h.setSelectionBehavior(QAbstractItemView.SelectionBehavior.SelectRows)
        h.setSelectionMode(QAbstractItemView.SelectionMode.SingleSelection)
        h.setEditTriggers(QAbstractItemView.EditTrigger.NoEditTriggers)
        bv.addWidget(h, 1)
        v.addWidget(box, 1)
        note = QLabel("Feriado com a loja fechada vira folga para todos e não conta como dia de trabalho. "
                      "Com a loja aberta, o app avisa para você confirmar a autorização na convenção coletiva.")
        note.setObjectName("hint")
        note.setWordWrap(True)
        v.addWidget(note)

    def refresh_holidays(self) -> None:
        year = str(self.hol_year.value())
        rows = [x for x in dbm.list_holidays() if x["day"].startswith(year)]
        h = self.hol_table
        h.setRowCount(len(rows))
        for r, x in enumerate(rows):
            d = date.fromisoformat(x["day"])
            cells = [f"{DAY_SHORT[d.weekday()]} {d:%d/%m/%Y}", x["name"],
                     "Loja aberta" if x["open"] else "Loja fechada"]
            for c, text in enumerate(cells):
                it = QTableWidgetItem(text)
                it.setData(ROLE_EMP, x)
                if c == 2:
                    it.setForeground(QColor(P["success_text"] if x["open"] else P["danger_text"]))
                h.setItem(r, c, it)

    def _selected_holiday(self) -> dict | None:
        row = self.hol_table.currentRow()
        if row < 0:
            QMessageBox.information(self, "Selecione", "Selecione um feriado na lista.")
            return None
        return self.hol_table.item(row, 0).data(ROLE_EMP)

    def add_holiday(self) -> None:
        d = HolidayDialog(self, self.hol_year.value())
        if d.exec():
            dbm.upsert_holiday(*d.result_data)
            self.hol_year.setValue(d.result_data[0].year)
            self.refresh_holidays()
            self.toast("Feriado salvo")

    def import_holidays(self) -> None:
        n = dbm.add_holidays_if_missing(national_holidays(self.hol_year.value()), open_=True)
        self.refresh_holidays()
        self.toast(f"{n} feriado(s) importado(s)" if n else "Os feriados deste ano já estavam cadastrados",
                   "ok" if n else "warn")

    def toggle_holiday(self) -> None:
        x = self._selected_holiday()
        if x:
            dbm.set_holiday_open(date.fromisoformat(x["day"]), not x["open"])
            self.refresh_holidays()

    def remove_holiday(self) -> None:
        x = self._selected_holiday()
        if x:
            dbm.delete_holiday(date.fromisoformat(x["day"]))
            self.refresh_holidays()
            self.toast("Feriado removido")

    # ------------------------------------------------------------ configurações
    def _build_settings(self) -> None:
        v, _ = self._page("Configurações", "Funcionamento da loja e regras aplicadas à escala")
        box = make_card()
        bv = QVBoxLayout(box)
        bv.setContentsMargins(24, 22, 24, 22)
        bv.setSpacing(14)
        title = QLabel("Dias de funcionamento")
        title.setObjectName("cardTitle")
        sub = QLabel("Marque os dias em que a loja abre. Dias fechados contam como descanso.")
        sub.setObjectName("muted")
        bv.addWidget(title)
        bv.addWidget(sub)
        chips = QHBoxLayout()
        chips.setSpacing(10)
        self.day_checks: list[QPushButton] = []
        for name in DAYS:
            b = pointer(QPushButton(name))
            b.setObjectName("chip")
            b.setCheckable(True)
            b.setChecked(True)
            self.day_checks.append(b)
            chips.addWidget(b)
        chips.addStretch()
        bv.addLayout(chips)

        self.min_staff = QSpinBox()
        self.min_staff.setRange(1, 50)
        self.min_staff.setSuffix(" pessoa(s) por dia, em cada loja")
        self.sunday_weeks = QSpinBox()
        self.sunday_weeks.setRange(2, 8)
        self.sunday_weeks.setSuffix(" semanas")
        rules = QHBoxLayout()
        rules.setSpacing(16)
        rules.addLayout(labeled("Cobertura mínima", self.min_staff), 1)
        rules.addLayout(labeled("Folga em domingo ao menos 1 vez a cada", self.sunday_weeks), 1)
        bv.addLayout(rules)
        save = pointer(QPushButton("Salvar configurações"))
        save.clicked.connect(self.save_settings)
        bv.addWidget(save, 0, Qt.AlignmentFlag.AlignLeft)
        v.addWidget(box)

        info = make_card()
        iv = QVBoxLayout(info)
        iv.setContentsMargins(24, 22, 24, 22)
        iv.setSpacing(8)
        it = QLabel("O que o app confere")
        it.setObjectName("cardTitle")
        iv.addWidget(it)
        checked = QLabel(
            "• 5 dias de trabalho e 2 de descanso por semana\n"
            "• No máximo 5 dias seguidos, inclusive na virada de uma semana para a outra\n"
            "• Descanso mínimo de 11 h entre jornadas e intervalo de 1 h em jornadas acima de 6 h\n"
            "• Folga em domingo no ciclo configurado (a lei do comércio prevê ao menos 1 a cada 3 semanas)\n"
            "• Cobertura mínima por loja e trabalho em feriados")
        checked.setObjectName("muted")
        pending = QLabel("Ainda não considera: adicional noturno, banco de horas, férias e afastamentos, "
                         "feriados estaduais ou municipais (cadastre-os) e a convenção coletiva da categoria. "
                         "Confira a escala com o RH, o contador ou o sindicato antes de publicar.")
        pending.setObjectName("hint")
        pending.setWordWrap(True)
        iv.addWidget(checked)
        iv.addSpacing(6)
        iv.addWidget(pending)
        v.addWidget(info)
        v.addStretch()

    def load_settings(self) -> None:
        s = dbm.get_settings()
        for i, b in enumerate(self.day_checks):
            b.setChecked(i in s["open_days"])
        self.min_staff.setValue(s["min_staff"])
        self.sunday_weeks.setValue(s["sunday_weeks"])

    def save_settings(self) -> None:
        days = [i for i, b in enumerate(self.day_checks) if b.isChecked()]
        if len(days) < 5:
            QMessageBox.warning(self, "Configuração inválida",
                                "Marque pelo menos cinco dias de funcionamento para permitir a escala 5×2.")
            return
        dbm.save_open_days(days)
        dbm.save_rules(self.min_staff.value(), self.sunday_weeks.value())
        self.toast("Configurações salvas")


def main() -> None:
    dbm.init_db()
    app = QApplication(sys.argv)
    app.setStyle("Fusion")
    apply_theme(app)
    app.setWindowIcon(brand_icon())
    window = MainWindow()
    window.show()
    sys.exit(app.exec())
