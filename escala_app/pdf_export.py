"""Exportação da escala semanal em PDF (ReportLab)."""
from __future__ import annotations

from xml.sax.saxutils import escape

from .rules import DAY_SHORT, fmt_shifts, is_open, shift_hours

STATES = {
    "work": ("#d1fae5", "#047857", "Trabalho"),
    "off": ("#ede9fe", "#6d28d9", "Folga"),
    "closed": ("#ffe4e6", "#be123c", "Fechado"),
    "none": ("#f3f4f8", "#9a97b5", "—"),
}


def export_week_pdf(path, week, employees, assign, holidays, open_days) -> None:
    """Gera o PDF da semana: uma tabela por loja, coluna única de funcionário + 7 dias."""
    from reportlab.lib import colors
    from reportlab.lib.enums import TA_CENTER
    from reportlab.lib.pagesizes import A4, landscape
    from reportlab.lib.styles import ParagraphStyle, getSampleStyleSheet
    from reportlab.lib.units import mm
    from reportlab.platypus import Paragraph, SimpleDocTemplate, Spacer, Table, TableStyle

    hexc = colors.HexColor
    styles = getSampleStyleSheet()
    title = ParagraphStyle("t", parent=styles["Title"], alignment=0, textColor=hexc("#1e1b4b"),
                           fontSize=22, leading=26, spaceAfter=2)
    sub = ParagraphStyle("s", parent=styles["Normal"], textColor=hexc("#6f6a93"), fontSize=10)
    store_style = ParagraphStyle("st", parent=styles["Heading2"], textColor=hexc("#6d28d9"),
                                 fontSize=13, spaceBefore=14, spaceAfter=6, keepWithNext=1)
    cell = ParagraphStyle("c", parent=styles["Normal"], fontSize=8.5, leading=11)
    center = ParagraphStyle("cc", parent=cell, alignment=TA_CENTER, fontName="Helvetica-Bold")
    head = ParagraphStyle("h", parent=cell, alignment=TA_CENTER, textColor=colors.white,
                          fontName="Helvetica-Bold", leading=10)
    head_left = ParagraphStyle("hl", parent=head, alignment=0)
    note = ParagraphStyle("n", parent=styles["Italic"], fontSize=8, textColor=hexc("#6f6a93"))

    header = [Paragraph("Funcionário", head_left)]
    for d in week:
        text = f"{DAY_SHORT[d.weekday()].upper()}<br/>{d:%d/%m}"
        h = holidays.get(d)
        if h:
            text += f'<br/><font size="6">{escape(h["name"])}</font>'
        header.append(Paragraph(text, head))

    story = [Paragraph("ESCALA SEMANAL", title),
             Paragraph(f"{week[0]:%d/%m/%Y} a {week[-1]:%d/%m/%Y}", sub), Spacer(1, 4)]

    stores: dict[str, list[dict]] = {}
    for e in employees:
        stores.setdefault(e["store"], []).append(e)

    widths = [62 * mm] + [30 * mm] * 7
    for store, emps in stores.items():
        rows, style = [header], [
            ("BACKGROUND", (0, 0), (-1, 0), hexc("#5b21b6")),
            ("VALIGN", (0, 0), (-1, -1), "MIDDLE"),
            ("TOPPADDING", (0, 0), (-1, -1), 6), ("BOTTOMPADDING", (0, 0), (-1, -1), 6),
            ("LINEBELOW", (0, 1), (-1, -1), 0.4, hexc("#ece8fb")),
        ]
        for r, e in enumerate(emps, start=1):
            days = assign.get(e["id"], {})
            hours = sum(1 for d in week if days.get(d) == 1) * shift_hours(e)
            info = (f'<b>{escape(e["name"])}</b><br/><font size="7" color="#6f6a93">'
                    f'{escape(e["role"])} · {escape(fmt_shifts(e))}<br/>{hours:g} h na semana</font>')
            row = [Paragraph(info, cell)]
            for c, d in enumerate(week, start=1):
                if not is_open(d, open_days, holidays):
                    state, label = "closed", "Fechado"
                    h = holidays.get(d)
                    if h and not h["open"]:
                        label = escape(h["name"])
                else:
                    w = days.get(d)
                    state = "none" if w is None else ("work" if w == 1 else "off")
                    label = STATES[state][2]
                bg, fg, _ = STATES[state]
                row.append(Paragraph(f'<font color="{fg}">{label}</font>', center))
                style.append(("BACKGROUND", (c, r), (c, r), hexc(bg)))
                style.append(("LINEBEFORE", (c, r), (c, r), 2, colors.white))
            rows.append(row)
        table = Table(rows, colWidths=widths, repeatRows=1, hAlign="LEFT")
        table.setStyle(TableStyle(style))
        story += [Paragraph(escape(store), store_style), table]

    story += [Spacer(1, 12),
              Paragraph("Documento gerado pelo Escala • Gestão de Jornadas. Confira acordos e convenções "
                        "coletivas aplicáveis antes de publicar a escala.", note)]

    def footer(canvas, doc):
        canvas.saveState()
        canvas.setFont("Helvetica", 7.5)
        canvas.setFillColor(hexc("#9a97b5"))
        canvas.drawRightString(landscape(A4)[0] - 12 * mm, 7 * mm, f"Escala • página {doc.page}")
        canvas.restoreState()

    SimpleDocTemplate(str(path), pagesize=landscape(A4), rightMargin=12 * mm, leftMargin=12 * mm,
                      topMargin=12 * mm, bottomMargin=14 * mm, title="Escala semanal",
                      author="Escala").build(story, onFirstPage=footer, onLaterPages=footer)
