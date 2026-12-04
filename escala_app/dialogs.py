"""Diálogos de cadastro (funcionário e feriado)."""
from __future__ import annotations

from PySide6.QtCore import QDate, QTime, Qt
from PySide6.QtWidgets import (QCheckBox, QComboBox, QCompleter, QDateEdit, QDialog, QFormLayout,
                               QFrame, QGridLayout, QHBoxLayout, QLabel, QLineEdit, QMessageBox,
                               QPushButton, QScrollArea, QSpinBox, QTimeEdit, QVBoxLayout, QWidget)

from .rules import (WORK_DAYS, employee_alerts, fmt_shifts, hour_options, shift_hours, to_min)


def _time_edit(h: int, m: int) -> QTimeEdit:
    w = QTimeEdit(QTime(h, m))
    w.setDisplayFormat("HH:mm")
    return w


def _qtime(text: str) -> QTime:
    return QTime.fromString(text[:5], "HH:mm")


class EmployeeDialog(QDialog):
    def __init__(self, parent=None, employee: dict | None = None, stores=(), roles=()):
        super().__init__(parent)
        self.setWindowTitle("Cadastrar funcionário" if employee is None else "Editar funcionário")
        self.setMinimumWidth(540)
        self.result_data = None

        lay = QVBoxLayout(self)
        lay.setContentsMargins(30, 26, 30, 24)
        lay.setSpacing(14)
        title = QLabel("Novo funcionário" if employee is None else "Editar funcionário")
        title.setObjectName("dialogTitle")
        sub = QLabel("Informe quem é a pessoa e os períodos de trabalho de cada dia.")
        sub.setObjectName("muted")
        lay.addWidget(title)
        lay.addWidget(sub)

        form = QFormLayout()
        form.setVerticalSpacing(10)
        form.setHorizontalSpacing(16)
        self.name = QLineEdit()
        self.name.setPlaceholderText("Nome completo")
        self.role = QLineEdit()
        self.role.setPlaceholderText("Ex.: Vendedora, Caixa, Supervisor")
        self.store = QLineEdit()
        self.store.setPlaceholderText("Ex.: Matriz, Loja Centro")
        for field, items in ((self.role, roles), (self.store, stores)):
            if items:
                comp = QCompleter(sorted(set(items)), field)
                comp.setCaseSensitivity(Qt.CaseSensitivity.CaseInsensitive)
                field.setCompleter(comp)
        form.addRow("Nome", self.name)
        form.addRow("Função", self.role)
        form.addRow("Loja", self.store)
        lay.addLayout(form)

        self.s1a, self.s1b = _time_edit(8, 0), _time_edit(12, 0)
        self.s2a, self.s2b = _time_edit(15, 0), _time_edit(19, 0)
        grid = QGridLayout()
        grid.setHorizontalSpacing(12)
        grid.setVerticalSpacing(8)
        for row, (label, a, b) in enumerate((("Período 1", self.s1a, self.s1b),
                                             ("Período 2", self.s2a, self.s2b))):
            lab = QLabel(label)
            lab.setObjectName("fieldLabel")
            grid.addWidget(lab, row, 0)
            grid.addWidget(a, row, 1)
            grid.addWidget(QLabel("até"), row, 2)
            grid.addWidget(b, row, 3)
        self.no_second = QCheckBox("Sem segundo período (jornada em um bloco só)")
        self.no_second.toggled.connect(self._toggle_second)
        self.target = QSpinBox()
        self.target.setRange(1, 60)
        self.target.setValue(42)
        self.target.setSuffix(" h por semana")
        grid.addWidget(self.no_second, 2, 0, 1, 4)
        meta = QLabel("Meta semanal")
        meta.setObjectName("fieldLabel")
        grid.addWidget(meta, 3, 0)
        grid.addWidget(self.target, 3, 1, 1, 3)
        lay.addLayout(grid)

        self.preview = QLabel()
        self.preview.setObjectName("hint")
        self.preview.setTextFormat(Qt.TextFormat.RichText)
        self.preview.setWordWrap(True)
        lay.addWidget(self.preview)
        self._fix = None
        self.fix_btn = QPushButton("Ajustar horário para fechar a meta")
        self.fix_btn.setObjectName("secondary")
        self.fix_btn.clicked.connect(self.apply_fix)
        lay.addWidget(self.fix_btn)

        buttons = QHBoxLayout()
        buttons.addStretch()
        cancel = QPushButton("Cancelar")
        cancel.setObjectName("secondary")
        save = QPushButton("Salvar funcionário")
        cancel.clicked.connect(self.reject)
        save.clicked.connect(self.accept_data)
        buttons.addWidget(cancel)
        buttons.addWidget(save)
        lay.addLayout(buttons)

        if employee:
            self.name.setText(employee["name"])
            self.role.setText(employee["role"])
            self.store.setText(employee["store"])
            self.s1a.setTime(_qtime(employee["shift1_start"]))
            self.s1b.setTime(_qtime(employee["shift1_end"]))
            if employee.get("shift2_start"):
                self.s2a.setTime(_qtime(employee["shift2_start"]))
                self.s2b.setTime(_qtime(employee["shift2_end"]))
            else:
                self.no_second.setChecked(True)
            self.target.setValue(int(employee["target_hours"]))

        for w in (self.s1a, self.s1b, self.s2a, self.s2b):
            w.timeChanged.connect(self.update_preview)
        self.target.valueChanged.connect(self.update_preview)
        self.update_preview()

    def _toggle_second(self, checked: bool) -> None:
        self.s2a.setEnabled(not checked)
        self.s2b.setEnabled(not checked)
        self.update_preview()

    def _current(self) -> dict:
        second = not self.no_second.isChecked()
        return {
            "name": self.name.text().strip(),
            "shift1_start": self.s1a.time().toString("HH:mm"),
            "shift1_end": self.s1b.time().toString("HH:mm"),
            "shift2_start": self.s2a.time().toString("HH:mm") if second else "",
            "shift2_end": self.s2b.time().toString("HH:mm") if second else "",
            "target_hours": float(self.target.value()),
        }

    def update_preview(self) -> None:
        e = self._current()
        daily = shift_hours(e)
        lines = [f"<b>{daily:g} h por dia · {daily * 5:g} h por semana</b> (meta de {e['target_hours']:g} h)"]
        alerts = employee_alerts(e)
        for a in alerts:
            lines.append(f"<span style='color:#b45309'>• {a.text}</span>")
        if not alerts:
            lines.append("<span style='color:#047857'>• Jornada dentro dos limites conferidos pelo app.</span>")
        self.preview.setText("<br>".join(lines))
        options = hour_options(e) if daily > 0 else []
        self._fix = options[0] if options else None
        self.fix_btn.setVisible(self._fix is not None)
        if self._fix:
            self.fix_btn.setText(f"Ajustar horário para fechar a meta ({self._fix.label.lower()})")

    def apply_fix(self) -> None:
        if not self._fix:
            return
        new = self._fix.emp
        self.s1a.setTime(_qtime(new["shift1_start"]))
        self.s1b.setTime(_qtime(new["shift1_end"]))
        if new.get("shift2_start"):
            self.s2a.setTime(_qtime(new["shift2_start"]))
            self.s2b.setTime(_qtime(new["shift2_end"]))
        self.update_preview()

    def accept_data(self) -> None:
        name, role, store = (self.name.text().strip(), self.role.text().strip(), self.store.text().strip())
        if not name or not role or not store:
            QMessageBox.warning(self, "Dados incompletos", "Preencha nome, função e loja.")
            return
        e = self._current()
        if to_min(e["shift1_end"]) <= to_min(e["shift1_start"]):
            QMessageBox.warning(self, "Horário inválido", "No período 1, a saída deve ser depois da entrada.")
            return
        if e["shift2_start"]:
            if to_min(e["shift2_end"]) <= to_min(e["shift2_start"]):
                QMessageBox.warning(self, "Horário inválido", "No período 2, a saída deve ser depois da entrada.")
                return
            if to_min(e["shift2_start"]) < to_min(e["shift1_end"]):
                QMessageBox.warning(self, "Horário inválido", "O período 2 deve começar depois do fim do período 1.")
                return
        self.result_data = (name, role, store, e["shift1_start"], e["shift1_end"],
                            e["shift2_start"], e["shift2_end"], int(e["target_hours"]))
        self.accept()


class HoursAdjustDialog(QDialog):
    """Propõe, para cada pessoa abaixo da meta, como completar as horas semanais."""

    def __init__(self, parent, adjustable: list):
        super().__init__(parent)
        self.setWindowTitle("Ajustar horários para fechar a meta")
        self.setMinimumWidth(680)
        self.choices = {e["id"]: opts[0] for e, opts in adjustable}  # padrão: 1ª sugestão
        self._rows = []
        lay = QVBoxLayout(self)
        lay.setContentsMargins(30, 26, 30, 24)
        lay.setSpacing(14)
        title = QLabel("Ajustar horários para fechar a meta")
        title.setObjectName("dialogTitle")
        sub = QLabel("A escala não pode ficar abaixo da meta semanal. Escolha como completar as horas de "
                     "cada pessoa: o novo horário será salvo no cadastro e usado na escala.")
        sub.setObjectName("muted")
        sub.setWordWrap(True)
        lay.addWidget(title)
        lay.addWidget(sub)

        inner = QWidget()
        il = QVBoxLayout(inner)
        il.setContentsMargins(0, 0, 6, 0)
        il.setSpacing(10)
        for e, opts in adjustable:
            box = QFrame()
            box.setObjectName("card")
            bl = QVBoxLayout(box)
            bl.setContentsMargins(18, 14, 18, 14)
            bl.setSpacing(6)
            name = QLabel(e["name"])
            name.setObjectName("cardTitle")
            weekly = shift_hours(e) * WORK_DAYS
            now = QLabel(f'Hoje: {fmt_shifts(e)} · {weekly:g} h por semana (meta de {e["target_hours"]:g} h)')
            now.setObjectName("muted")
            combo = QComboBox()
            for o in opts:
                combo.addItem(f"{o.label}: {fmt_shifts(o.emp)}")
            bl.addWidget(name)
            bl.addWidget(now)
            bl.addWidget(combo)
            il.addWidget(box)
            self._rows.append((e, opts, combo))
        il.addStretch()
        scroll = QScrollArea()
        scroll.setWidgetResizable(True)
        scroll.setFrameShape(QFrame.Shape.NoFrame)
        scroll.setMinimumHeight(min(135 * len(adjustable) + 10, 420))
        scroll.setWidget(inner)
        lay.addWidget(scroll, 1)

        buttons = QHBoxLayout()
        buttons.addStretch()
        cancel = QPushButton("Cancelar")
        cancel.setObjectName("secondary")
        ok = QPushButton("Aplicar e gerar escala")
        cancel.clicked.connect(self.reject)
        ok.clicked.connect(self.accept_data)
        buttons.addWidget(cancel)
        buttons.addWidget(ok)
        lay.addLayout(buttons)

    def accept_data(self) -> None:
        self.choices = {e["id"]: opts[max(combo.currentIndex(), 0)] for e, opts, combo in self._rows}
        self.accept()


class HolidayDialog(QDialog):
    def __init__(self, parent=None, year: int | None = None):
        super().__init__(parent)
        self.setWindowTitle("Adicionar feriado")
        self.setMinimumWidth(420)
        self.result_data = None
        lay = QVBoxLayout(self)
        lay.setContentsMargins(30, 26, 30, 24)
        lay.setSpacing(14)
        title = QLabel("Novo feriado")
        title.setObjectName("dialogTitle")
        lay.addWidget(title)
        form = QFormLayout()
        form.setVerticalSpacing(10)
        self.day = QDateEdit(QDate.currentDate() if not year else QDate(year, 1, 1))
        self.day.setCalendarPopup(True)
        self.day.setDisplayFormat("dd/MM/yyyy")
        self.name = QLineEdit()
        self.name.setPlaceholderText("Ex.: Aniversário da cidade")
        self.open = QCheckBox("A loja funciona neste dia")
        self.open.setChecked(True)
        form.addRow("Data", self.day)
        form.addRow("Nome", self.name)
        form.addRow("", self.open)
        lay.addLayout(form)
        buttons = QHBoxLayout()
        buttons.addStretch()
        cancel = QPushButton("Cancelar")
        cancel.setObjectName("secondary")
        save = QPushButton("Salvar feriado")
        cancel.clicked.connect(self.reject)
        save.clicked.connect(self.accept_data)
        buttons.addWidget(cancel)
        buttons.addWidget(save)
        lay.addLayout(buttons)

    def accept_data(self) -> None:
        name = self.name.text().strip()
        if not name:
            QMessageBox.warning(self, "Dados incompletos", "Informe o nome do feriado.")
            return
        self.result_data = (self.day.date().toPython(), name, self.open.isChecked())
        self.accept()
