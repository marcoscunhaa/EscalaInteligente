
import sys, sqlite3, json, random
from pathlib import Path
from datetime import date, datetime, timedelta
from PySide6.QtCore import Qt, QDate
from PySide6.QtGui import QFont, QColor
from PySide6.QtWidgets import (
    QApplication, QMainWindow, QWidget, QVBoxLayout, QHBoxLayout, QGridLayout,
    QLabel, QPushButton, QLineEdit, QComboBox, QTabWidget, QTableWidget,
    QTableWidgetItem, QMessageBox, QDialog, QFormLayout, QTimeEdit, QCheckBox,
    QDateEdit, QSpinBox, QHeaderView, QGroupBox, QAbstractItemView
)

APP_DIR = Path(__file__).resolve().parent
DB_PATH = APP_DIR / "escala.db"
DAYS = ["Segunda", "Terça", "Quarta", "Quinta", "Sexta", "Sábado", "Domingo"]
DAY_SHORT = ["Seg", "Ter", "Qua", "Qui", "Sex", "Sáb", "Dom"]

def db():
    con = sqlite3.connect(DB_PATH)
    con.row_factory = sqlite3.Row
    return con

def init_db():
    with db() as c:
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

def fmt_time(t):
    return t[:5] if t else "—"

def shift_hours(e):
    def mins(a,b):
        if not a or not b: return 0
        ah,am=map(int,a.split(":")); bh,bm=map(int,b.split(":"))
        return (bh*60+bm)-(ah*60+am)
    total=mins(e["shift1_start"],e["shift1_end"])+mins(e["shift2_start"],e["shift2_end"])
    return total/60

def week_monday(d):
    return d - timedelta(days=d.weekday())

def consecutive_violation(worked_dates):
    ds=set(worked_dates)
    if not ds: return None
    start=min(ds)-timedelta(days=5)
    end=max(ds)
    run=0
    cur=start
    while cur<=end:
        if cur in ds:
            run+=1
            if run>=6: return cur
        else: run=0
        cur+=timedelta(days=1)
    return None

class EmployeeDialog(QDialog):
    def __init__(self, parent=None, employee=None):
        super().__init__(parent)
        self.setWindowTitle("Cadastrar funcionário" if employee is None else "Editar funcionário")
        self.setMinimumWidth(420)
        self.result_data=None
        lay=QVBoxLayout(self); form=QFormLayout()
        self.name=QLineEdit(); self.role=QLineEdit(); self.store=QLineEdit()
        self.store.setPlaceholderText("Ex.: Matriz, Loja Centro...")
        self.s1a=QTimeEdit(); self.s1b=QTimeEdit(); self.s2a=QTimeEdit(); self.s2b=QTimeEdit()
        for w in (self.s1a,self.s1b,self.s2a,self.s2b): w.setDisplayFormat("HH:mm")
        self.s1a.setTime(self.s1a.time().fromString("08:00","HH:mm"))
        self.s1b.setTime(self.s1b.time().fromString("12:00","HH:mm"))
        self.s2a.setTime(self.s2a.time().fromString("15:00","HH:mm"))
        self.s2b.setTime(self.s2b.time().fromString("19:00","HH:mm"))
        self.target=QSpinBox(); self.target.setRange(1,60); self.target.setValue(42); self.target.setSuffix(" h/semana")
        self.no_second=QCheckBox("Funcionário não tem segundo período")
        self.no_second.toggled.connect(lambda v: [self.s2a.setEnabled(not v),self.s2b.setEnabled(not v)])
        form.addRow("Nome completo",self.name); form.addRow("Função",self.role); form.addRow("Loja",self.store)
        form.addRow("Entrada (período 1)",self.s1a); form.addRow("Saída (período 1)",self.s1b)
        form.addRow("Entrada (período 2)",self.s2a); form.addRow("Saída (período 2)",self.s2b)
        form.addRow("",self.no_second); form.addRow("Meta semanal",self.target)
        lay.addLayout(form)
        buttons=QHBoxLayout(); save=QPushButton("Salvar funcionário"); cancel=QPushButton("Cancelar")
        save.clicked.connect(self.accept_data); cancel.clicked.connect(self.reject)
        buttons.addWidget(cancel); buttons.addWidget(save); lay.addLayout(buttons)
        if employee:
            self.name.setText(employee["name"]); self.role.setText(employee["role"]); self.store.setText(employee["store"])
            self.s1a.setTime(self.s1a.time().fromString(employee["shift1_start"],"HH:mm"))
            self.s1b.setTime(self.s1b.time().fromString(employee["shift1_end"],"HH:mm"))
            if employee["shift2_start"]:
                self.s2a.setTime(self.s2a.time().fromString(employee["shift2_start"],"HH:mm"))
                self.s2b.setTime(self.s2b.time().fromString(employee["shift2_end"],"HH:mm"))
            else: self.no_second.setChecked(True)
            self.target.setValue(int(employee["target_hours"]))
    def accept_data(self):
        name=self.name.text().strip(); role=self.role.text().strip(); store=self.store.text().strip()
        if not name or not role or not store:
            QMessageBox.warning(self,"Dados incompletos","Preencha nome, função e loja."); return
        a=self.s1a.time().toString("HH:mm"); b=self.s1b.time().toString("HH:mm")
        c="" if self.no_second.isChecked() else self.s2a.time().toString("HH:mm")
        d="" if self.no_second.isChecked() else self.s2b.time().toString("HH:mm")
        def duration(x,y):
            if not x: return 0
            return (int(y[:2])*60+int(y[3:]))-(int(x[:2])*60+int(x[3:]))
        if duration(a,b)<=0 or (c and duration(c,d)<=0):
            QMessageBox.warning(self,"Horário inválido","A saída deve ser posterior à entrada em cada período."); return
        self.result_data=(name,role,store,a,b,c,d,self.target.value())
        self.accept()

class MainWindow(QMainWindow):
    def __init__(self):
        super().__init__()
        self.setWindowTitle("Escala • Gestão inteligente")
        self.resize(1180,780)
        root=QWidget(); self.setCentralWidget(root); outer=QVBoxLayout(root); outer.setContentsMargins(26,22,26,22); outer.setSpacing(16)
        header=QHBoxLayout()
        brand=QVBoxLayout(); title=QLabel("ESCALA"); title.setObjectName("brand")
        subtitle=QLabel("GESTÃO DE JORNADAS • PLANEJAMENTO 5×2"); subtitle.setObjectName("subbrand")
        brand.addWidget(title); brand.addWidget(subtitle); header.addLayout(brand); header.addStretch()
        self.week_label=QLabel("Organize equipes com clareza e segurança"); self.week_label.setObjectName("muted")
        header.addWidget(self.week_label); outer.addLayout(header)
        self.tabs=QTabWidget(); outer.addWidget(self.tabs)
        self.employees_tab=QWidget(); self.tabs.addTab(self.employees_tab,"  Funcionários  ")
        self.schedule_tab=QWidget(); self.tabs.addTab(self.schedule_tab,"  Escala semanal  ")
        self.settings_tab=QWidget(); self.tabs.addTab(self.settings_tab,"  Configurações  ")
        self.build_employees(); self.build_schedule(); self.build_settings()
        self.refresh_employees(); self.load_settings()
    def card(self, title, desc=""):
        box=QGroupBox(title); box.setObjectName("panel")
        v=QVBoxLayout(box)
        if desc:
            l=QLabel(desc); l.setObjectName("muted"); l.setWordWrap(True); v.addWidget(l)
        return box,v
    def build_employees(self):
        v=QVBoxLayout(self.employees_tab); v.setContentsMargins(8,16,8,8); v.setSpacing(14)
        box,inside=self.card("Equipe cadastrada","Cadastre função, loja e os períodos de trabalho de cada pessoa.")
        row=QHBoxLayout(); self.emp_count=QLabel("0 funcionários"); self.emp_count.setObjectName("metric")
        row.addWidget(self.emp_count); row.addStretch()
        add=QPushButton("+  Novo funcionário"); add.clicked.connect(self.add_employee); row.addWidget(add)
        edit=QPushButton("Editar"); edit.setObjectName("secondary"); edit.clicked.connect(self.edit_employee); row.addWidget(edit)
        delete=QPushButton("Excluir"); delete.setObjectName("danger"); delete.clicked.connect(self.delete_employee); row.addWidget(delete)
        inside.addLayout(row)
        self.emp_table=QTableWidget(0,7); self.emp_table.setHorizontalHeaderLabels(["Funcionário","Função","Loja","Período 1","Período 2","Horas/dia","Meta semanal"])
        self.emp_table.horizontalHeader().setSectionResizeMode(QHeaderView.Stretch); self.emp_table.setSelectionBehavior(QAbstractItemView.SelectRows); self.emp_table.setEditTriggers(QAbstractItemView.NoEditTriggers)
        inside.addWidget(self.emp_table); v.addWidget(box)
        note=QLabel("Atenção: o horário informado é aplicado em cada dia de trabalho. O sistema compara 5 dias × horas diárias com a meta semanal.")
        note.setObjectName("hint"); note.setWordWrap(True); v.addWidget(note)
    def refresh_employees(self):
        with db() as c: rows=c.execute("SELECT * FROM employees WHERE active=1 ORDER BY store,name").fetchall()
        self.emp_table.setRowCount(len(rows))
        for r,e in enumerate(rows):
            vals=[e["name"],e["role"],e["store"],f'{fmt_time(e["shift1_start"])}–{fmt_time(e["shift1_end"])}',
                  f'{fmt_time(e["shift2_start"])}–{fmt_time(e["shift2_end"])}' if e["shift2_start"] else "—",
                  f'{shift_hours(e):g} h',f'{e["target_hours"]:g} h']
            for col,val in enumerate(vals): self.emp_table.setItem(r,col,QTableWidgetItem(str(val)))
            self.emp_table.item(r,0).setData(Qt.UserRole,e["id"])
        self.emp_count.setText(f"{len(rows)} funcionário(s)")
    def selected_employee(self):
        row=self.emp_table.currentRow()
        if row<0: return None
        eid=self.emp_table.item(row,0).data(Qt.UserRole)
        with db() as c: return c.execute("SELECT * FROM employees WHERE id=?",(eid,)).fetchone()
    def add_employee(self):
        d=EmployeeDialog(self)
        if d.exec():
            with db() as c: c.execute("INSERT INTO employees(name,role,store,shift1_start,shift1_end,shift2_start,shift2_end,target_hours) VALUES(?,?,?,?,?,?,?,?)",d.result_data)
            self.refresh_employees(); self.refresh_schedule()
    def edit_employee(self):
        e=self.selected_employee()
        if not e: QMessageBox.information(self,"Selecione","Selecione um funcionário."); return
        d=EmployeeDialog(self,e)
        if d.exec():
            with db() as c: c.execute("""UPDATE employees SET name=?,role=?,store=?,shift1_start=?,shift1_end=?,shift2_start=?,shift2_end=?,target_hours=? WHERE id=?""",(*d.result_data,e["id"]))
            self.refresh_employees(); self.refresh_schedule()
    def delete_employee(self):
        e=self.selected_employee()
        if not e: QMessageBox.information(self,"Selecione","Selecione um funcionário."); return
        if QMessageBox.question(self,"Confirmar",f"Excluir {e['name']}?") == QMessageBox.Yes:
            with db() as c:
                c.execute("DELETE FROM assignments WHERE employee_id=?",(e["id"],))
                c.execute("UPDATE employees SET active=0 WHERE id=?",(e["id"],))
            self.refresh_employees(); self.refresh_schedule()
    def build_schedule(self):
        v=QVBoxLayout(self.schedule_tab); v.setContentsMargins(8,16,8,8); v.setSpacing(12)
        box,inside=self.card("Planejamento da semana","Gere a escala 5×2, confira folgas e faça trocas sem permitir seis dias consecutivos.")
        controls=QHBoxLayout()
        self.week_date=QDateEdit(); self.week_date.setCalendarPopup(True); self.week_date.setDate(QDate.currentDate())
        controls.addWidget(QLabel("Semana de referência:")); controls.addWidget(self.week_date)
        gen=QPushButton("Gerar escala"); gen.clicked.connect(self.generate_schedule); controls.addWidget(gen)
        pdf=QPushButton("Exportar PDF"); pdf.setObjectName("secondary"); pdf.clicked.connect(self.export_pdf); controls.addWidget(pdf)
        controls.addStretch(); inside.addLayout(controls)
        self.schedule_info=QLabel("Selecione uma semana e gere a escala."); self.schedule_info.setObjectName("muted"); inside.addWidget(self.schedule_info)
        self.schedule_table=QTableWidget(0,10); self.schedule_table.setHorizontalHeaderLabels(["Funcionário","Loja"]+DAY_SHORT+["Horas"])
        self.schedule_table.horizontalHeader().setSectionResizeMode(QHeaderView.Stretch); self.schedule_table.setEditTriggers(QAbstractItemView.NoEditTriggers)
        inside.addWidget(self.schedule_table)
        swaprow=QHBoxLayout()
        self.swap_a=QComboBox(); self.swap_b=QComboBox(); self.swap_day_combo=QComboBox(); self.swap_day2_combo=QComboBox()
        swaprow.addWidget(QLabel("Trocar folga/trabalho:")); swaprow.addWidget(self.swap_a,2); swaprow.addWidget(self.swap_b,2); swaprow.addWidget(self.swap_day_combo,1); swaprow.addWidget(QLabel("⇄")); swaprow.addWidget(self.swap_day2_combo,1)
        swap=QPushButton("Aplicar troca"); swap.clicked.connect(self.apply_swap); swaprow.addWidget(swap)
        inside.addLayout(swaprow); v.addWidget(box)
        hint=QLabel("A troca envolve dois dias da mesma semana: em um dia uma pessoa trabalha e a outra folga, e no outro dia é o contrário. É aceita somente quando mantém cinco dias de trabalho para cada pessoa e não cria seis dias consecutivos.")
        hint.setObjectName("hint"); hint.setWordWrap(True); v.addWidget(hint)
        self.week_date.dateChanged.connect(self.refresh_schedule)
    def current_week(self):
        d=self.week_date.date().toPython()
        mon=week_monday(d)
        return [mon+timedelta(days=i) for i in range(7)]
    def get_open_days(self):
        with db() as c: row=c.execute("SELECT open_days FROM settings WHERE id=1").fetchone()
        return set(json.loads(row["open_days"]))
    def refresh_schedule(self):
        if not hasattr(self,"schedule_table"): return
        days=self.current_week()
        with db() as c:
            employees=c.execute("SELECT * FROM employees WHERE active=1 ORDER BY store,name").fetchall()
            assignments=c.execute("SELECT * FROM assignments WHERE work_date BETWEEN ? AND ?",(days[0].isoformat(),days[-1].isoformat())).fetchall()
        amap={(a["employee_id"],a["work_date"]):a["worked"] for a in assignments}
        self.schedule_table.setRowCount(len(employees))
        for r,e in enumerate(employees):
            self.schedule_table.setItem(r,0,QTableWidgetItem(e["name"])); self.schedule_table.setItem(r,1,QTableWidgetItem(e["store"]))
            hours=0
            for i,d in enumerate(days):
                worked=amap.get((e["id"],d.isoformat()),None)
                txt="—" if worked is None else ("TRABALHO" if worked else "FOLGA")
                item=QTableWidgetItem(txt); item.setTextAlignment(Qt.AlignCenter)
                if worked==1: item.setBackground(QColor("#e5f4ef")); item.setForeground(QColor("#176b52")); hours+=shift_hours(e)
                elif worked==0: item.setBackground(QColor("#f1efff")); item.setForeground(QColor("#6456a6"))
                self.schedule_table.setItem(r,i+2,item)
            self.schedule_table.setItem(r,9,QTableWidgetItem(f"{hours:g} h"))
            self.schedule_table.item(r,0).setData(Qt.UserRole,e["id"])
        self.swap_a.clear(); self.swap_b.clear()
        for e in employees:
            label=f'{e["name"]} · {e["store"]}'
            self.swap_a.addItem(label,e["id"]); self.swap_b.addItem(label,e["id"])
        self.swap_day_combo.clear(); self.swap_day2_combo.clear()
        for d in days:
            label=f"{DAY_SHORT[d.weekday()]} {d.strftime('%d/%m')}"
            self.swap_day_combo.addItem(label,d.isoformat()); self.swap_day2_combo.addItem(label,d.isoformat())
        if self.swap_day2_combo.count()>1: self.swap_day2_combo.setCurrentIndex(1)
        self.week_label.setText(f"Semana: {days[0].strftime('%d/%m/%Y')} a {days[-1].strftime('%d/%m/%Y')}")
    def generate_schedule(self):
        days=self.current_week(); open_days=self.get_open_days()
        if len(open_days)<5:
            QMessageBox.warning(self,"Dias insuficientes","Para uma escala 5×2, a loja precisa abrir em pelo menos cinco dias."); return
        with db() as c:
            emps=c.execute("SELECT * FROM employees WHERE active=1 ORDER BY store,name").fetchall()
            if not emps: QMessageBox.information(self,"Equipe vazia","Cadastre funcionários antes de gerar a escala."); return
            c.execute("DELETE FROM assignments WHERE work_date BETWEEN ? AND ?",(days[0].isoformat(),days[-1].isoformat()))
            warnings=[]
            for idx,e in enumerate(emps):
                available=[i for i in range(7) if i in open_days]
                # Folgas rotativas, sempre dois dias dentro da semana.
                off={available[(idx*2+j)%len(available)] for j in range(2)}
                work=[i for i in available if i not in off]
                # Se a loja abre 5 dias, os dois dias fechados também são descanso.
                if len(work)>5:
                    work=work[:5]
                # Se abre 6 ou 7 dias, seleciona exatamente 5 dias de trabalho.
                if len(work)<5:
                    candidates=[i for i in available if i not in work]
                    work=(work+candidates)[:5]
                for i,d in enumerate(days):
                    is_work=(i in work)
                    c.execute("INSERT OR REPLACE INTO assignments(employee_id,work_date,worked) VALUES(?,?,?)",(e["id"],d.isoformat(),int(is_work)))
                actual=shift_hours(e)*5
                if abs(actual-float(e["target_hours"]))>0.01:
                    warnings.append(f'{e["name"]}: {actual:g} h/semana pelo horário cadastrado; meta {e["target_hours"]:g} h.')
            self.schedule_info.setText("Escala gerada. " + (("Ajustes necessários: "+" | ".join(warnings)) if warnings else "Todos os horários cadastrados atingem a meta semanal."))
        self.refresh_schedule()
        if warnings:
            QMessageBox.warning(self,"Escala gerada com alertas","A escala 5×2 foi criada, mas a jornada não fecha a meta para:\n\n"+"\n".join(warnings)+"\n\nAjuste os períodos de trabalho no cadastro.")
        else: QMessageBox.information(self,"Pronto","Escala semanal gerada com cinco dias de trabalho e dois dias de descanso.")
    def apply_swap(self):
        a=self.swap_a.currentData(); b=self.swap_b.currentData()
        d1=self.swap_day_combo.currentData(); d2=self.swap_day2_combo.currentData()
        if not a or not b or a==b:
            QMessageBox.warning(self,"Troca inválida","Selecione dois funcionários diferentes."); return
        if not d1 or not d2 or d1==d2:
            QMessageBox.warning(self,"Troca inválida","Escolha dois dias diferentes da mesma semana."); return
        week=self.current_week(); week_iso=[x.isoformat() for x in week]
        with db() as c:
            ea=c.execute("SELECT * FROM employees WHERE id=?",(a,)).fetchone()
            eb=c.execute("SELECT * FROM employees WHERE id=?",(b,)).fetchone()
            if ea["store"]!=eb["store"]:
                QMessageBox.warning(self,"Lojas diferentes","A troca só pode ocorrer entre funcionários da mesma loja."); return
            def worked(eid,day):
                r=c.execute("SELECT worked FROM assignments WHERE employee_id=? AND work_date=?",(eid,day)).fetchone()
                return None if r is None else r["worked"]
            st={(eid,day):worked(eid,day) for eid in (a,b) for day in (d1,d2)}
            if any(v is None for v in st.values()):
                QMessageBox.warning(self,"Escala não gerada","Gere a escala da semana antes de realizar trocas."); return
            if st[(a,d1)]==st[(b,d1)] or st[(a,d2)]==st[(b,d2)]:
                QMessageBox.warning(self,"Sem alteração","Em cada um dos dois dias, uma pessoa precisa estar de folga e a outra trabalhando."); return
            if st[(a,d1)]==st[(a,d2)]:
                QMessageBox.warning(self,"Troca inválida","Quem folga em um dia precisa trabalhar no outro. Escolha dois dias em que as folgas se alternam."); return
            for eid in (a,b):
                for day in (d1,d2):
                    c.execute("UPDATE assignments SET worked=? WHERE employee_id=? AND work_date=?",(1-st[(eid,day)],eid,day))
            for eid in (a,b):
                rows=c.execute("SELECT work_date FROM assignments WHERE employee_id=? AND work_date BETWEEN ? AND ? AND worked=1",(eid,week_iso[0],week_iso[-1])).fetchall()
                dates=[date.fromisoformat(x["work_date"]) for x in rows]
                if len(dates)!=5 or consecutive_violation(dates):
                    for (e2,day),old in st.items():
                        c.execute("UPDATE assignments SET worked=? WHERE employee_id=? AND work_date=?",(old,e2,day))
                    QMessageBox.warning(self,"Troca bloqueada","Essa troca quebraria a regra 5×2 ou criaria seis dias consecutivos. Nenhuma alteração foi aplicada."); return
        self.refresh_schedule(); QMessageBox.information(self,"Troca aplicada","A troca foi realizada e validada.")
    def build_settings(self):
        v=QVBoxLayout(self.settings_tab); v.setContentsMargins(8,16,8,8)
        box,inside=self.card("Funcionamento da loja","Marque os dias em que a unidade funciona. Os dias fechados são considerados descanso.")
        self.day_checks=[]
        grid=QGridLayout()
        for i,day in enumerate(DAYS):
            cb=QCheckBox(day); cb.setChecked(True); self.day_checks.append(cb); grid.addWidget(cb,i//4,i%4)
        inside.addLayout(grid)
        save=QPushButton("Salvar dias de funcionamento"); save.clicked.connect(self.save_settings); inside.addWidget(save)
        v.addWidget(box)
        info,iv=self.card("Regras da escala","O aplicativo aplica cinco dias de trabalho e dois dias de descanso por semana. A meta semanal é definida no cadastro de cada funcionário.")
        text=QLabel("Importante: o sistema valida a jornada semanal calculada a partir dos períodos cadastrados. Ele não substitui a conferência de convenção coletiva, intervalos legais, descanso entre jornadas, domingos/feriados ou regras específicas da categoria. A geração atual distribui dias de trabalho e folgas; não dimensiona cobertura mínima por função nem sobreposição de turnos.")
        text.setWordWrap(True); text.setObjectName("muted"); iv.addWidget(text); v.addWidget(info); v.addStretch()
    def load_settings(self):
        with db() as c: row=c.execute("SELECT open_days FROM settings WHERE id=1").fetchone()
        days=set(json.loads(row["open_days"]))
        for i,cb in enumerate(self.day_checks): cb.setChecked(i in days)
    def save_settings(self):
        days=[i for i,cb in enumerate(self.day_checks) if cb.isChecked()]
        if len(days)<5:
            QMessageBox.warning(self,"Configuração inválida","Marque pelo menos cinco dias de funcionamento para permitir a escala 5×2."); return
        with db() as c: c.execute("UPDATE settings SET open_days=? WHERE id=1",(json.dumps(days),))
        QMessageBox.information(self,"Salvo","Dias de funcionamento atualizados."); self.refresh_schedule()
    def export_pdf(self):
        try:
            from reportlab.lib import colors
            from reportlab.lib.pagesizes import landscape, A4
            from reportlab.platypus import SimpleDocTemplate, Table, TableStyle, Paragraph, Spacer
            from reportlab.lib.styles import getSampleStyleSheet, ParagraphStyle
            from reportlab.lib.units import mm
            from PySide6.QtWidgets import QFileDialog
            days=self.current_week()
            path,_=QFileDialog.getSaveFileName(self,"Exportar escala em PDF",f"escala_{days[0].isoformat()}.pdf","PDF (*.pdf)")
            if not path: return
            with db() as c:
                emps=c.execute("SELECT * FROM employees WHERE active=1 ORDER BY store,name").fetchall()
                ass=c.execute("SELECT * FROM assignments WHERE work_date BETWEEN ? AND ?",(days[0].isoformat(),days[-1].isoformat())).fetchall()
            amap={(x["employee_id"],x["work_date"]):x["worked"] for x in ass}
            if not ass:
                QMessageBox.warning(self,"Sem escala","Gere a escala antes de exportar."); return
            styles=getSampleStyleSheet()
            story=[Paragraph("ESCALA SEMANAL",ParagraphStyle("T",parent=styles["Title"],textColor=colors.HexColor("#18263b"),fontSize=20,spaceAfter=5)),
                   Paragraph(f"{days[0].strftime('%d/%m/%Y')} a {days[-1].strftime('%d/%m/%Y')}",styles["Normal"]),Spacer(1,8)]
            data=[["Funcionário","Função","Loja"]+[d.strftime("%a %d/%m") for d in days]+["Horas"]]
            for e in emps:
                hrs=0; row=[e["name"],e["role"],e["store"]]
                for d in days:
                    w=amap.get((e["id"],d.isoformat()))
                    row.append("Trabalho" if w==1 else ("Folga" if w==0 else "—"))
                    if w==1: hrs+=shift_hours(e)
                row.append(f"{hrs:g} h"); data.append(row)
            widths=[38*mm,28*mm,25*mm]+[18*mm]*7+[16*mm]
            table=Table(data,colWidths=widths,repeatRows=1)
            table.setStyle(TableStyle([
                ("BACKGROUND",(0,0),(-1,0),colors.HexColor("#18263b")),("TEXTCOLOR",(0,0),(-1,0),colors.white),
                ("FONTNAME",(0,0),(-1,0),"Helvetica-Bold"),("FONTSIZE",(0,0),(-1,-1),7),
                ("GRID",(0,0),(-1,-1),.35,colors.HexColor("#dce3ec")),("ROWBACKGROUNDS",(0,1),(-1,-1),[colors.white,colors.HexColor("#f5f7fa")]),
                ("ALIGN",(3,1),(-1,-1),"CENTER"),("VALIGN",(0,0),(-1,-1),"MIDDLE"),("TOPPADDING",(0,0),(-1,-1),7),("BOTTOMPADDING",(0,0),(-1,-1),7)
            ]))
            story += [table,Spacer(1,10),Paragraph("Documento gerado pelo Escala • Gestão de Jornadas. Confira acordos coletivos e regras aplicáveis antes da publicação.",styles["Italic"])]
            SimpleDocTemplate(path,pagesize=landscape(A4),rightMargin=12*mm,leftMargin=12*mm,topMargin=12*mm,bottomMargin=12*mm).build(story)
            QMessageBox.information(self,"PDF exportado",f"Arquivo salvo em:\n{path}")
        except Exception as ex: QMessageBox.critical(self,"Erro ao exportar",str(ex))

STYLE = """
QMainWindow, QWidget { background:#f3f5f9; color:#1d2939; font-family:'Segoe UI'; font-size:10pt; }
QLabel#brand { font-size:25pt; font-weight:800; letter-spacing:3px; color:#17263d; }
QLabel#subbrand { font-size:8pt; letter-spacing:2px; color:#748197; }
QLabel#muted { color:#78869a; }
QLabel#metric { font-size:15pt; font-weight:700; color:#263b59; }
QLabel#hint { color:#63758c; background:#eaf0f7; border-radius:9px; padding:12px; }
QTabWidget::pane { border:0; }
QTabBar::tab { background:#e8edf4; color:#66758b; padding:12px 22px; margin-right:6px; border-radius:8px; font-weight:600; }
QTabBar::tab:selected { background:#243b5a; color:white; }
QGroupBox#panel { background:white; border:1px solid #e5eaf1; border-radius:14px; margin-top:12px; padding:18px; font-size:12pt; font-weight:700; }
QGroupBox#panel::title { subcontrol-origin:margin; left:14px; padding:0 7px; color:#243b5a; }
QPushButton { background:#2f527b; color:white; border:0; border-radius:8px; padding:10px 16px; font-weight:600; }
QPushButton:hover { background:#3d6798; }
QPushButton#secondary { background:#e9eef5; color:#334a67; }
QPushButton#danger { background:#fae9e9; color:#a33c3c; }
QLineEdit, QComboBox, QTimeEdit, QDateEdit, QSpinBox { background:#fbfcfe; border:1px solid #dce3ec; border-radius:7px; padding:8px; min-height:20px; }
QTableWidget { background:white; border:1px solid #e5eaf1; border-radius:10px; gridline-color:#edf0f4; selection-background-color:#dce8f5; selection-color:#1d2939; }
QHeaderView::section { background:#edf1f6; color:#52637a; padding:9px; border:0; font-weight:700; }
QCheckBox { spacing:8px; padding:7px; }
"""

def main():
    init_db()
    app=QApplication(sys.argv); app.setStyle("Fusion"); app.setStyleSheet(STYLE)
    w=MainWindow(); w.show(); sys.exit(app.exec())

if __name__=="__main__": main()
