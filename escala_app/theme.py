"""Tema visual: paleta, folha de estilo (QSS) e ícones desenhados em código."""
from __future__ import annotations

import math
from string import Template

from PySide6.QtCore import QPointF, QRectF, Qt
from PySide6.QtGui import (QColor, QFont, QIcon, QLinearGradient, QPainter, QPen,
                           QPixmap, QPolygonF, QBrush)

PALETTE = {
    "bg": "#f4f2ff", "surface": "#ffffff", "border": "#e7e3fb", "text": "#1e1b3a",
    "muted": "#6f6a93", "ink": "#1e1b4b",
    "primary": "#7c3aed", "primary_dark": "#5b21b6", "accent": "#ec4899", "cyan": "#06b6d4",
    "success": "#10b981", "success_bg": "#d1fae5", "success_text": "#047857",
    "warn": "#f59e0b", "warn_bg": "#fef3c7", "warn_text": "#b45309",
    "danger": "#f43f5e", "danger_bg": "#ffe4e6", "danger_text": "#be123c",
    "info_bg": "#e0f2fe", "info_text": "#075985",
    "sidebar_top": "#1e1b4b", "sidebar_bottom": "#4c1d95",
}

QSS = Template("""
QMainWindow, QDialog { background: $bg; }
QWidget#root { background: $bg; }
QLabel { background: transparent; color: $text; }
QToolTip { background: $ink; color: white; border: 0; padding: 6px 10px; }

QLabel#pageTitle { font-size: 21pt; font-weight: 800; color: $ink; }
QLabel#pageSubtitle { color: $muted; font-size: 10.5pt; }
QLabel#dialogTitle { font-size: 16pt; font-weight: 800; color: $ink; }
QLabel#cardTitle { font-size: 12pt; font-weight: 700; color: $ink; }
QLabel#muted { color: $muted; }
QLabel#fieldLabel { color: $muted; font-size: 9pt; font-weight: 600; }
QLabel#hint { background: #f5f3ff; color: $primary_dark; border-radius: 12px; padding: 12px 14px; }
QLabel#statValue { font-size: 22pt; font-weight: 800; color: $ink; }
QLabel#statTitle { color: $text; font-weight: 700; }
QLabel#statCaption { color: $muted; font-size: 9pt; }
QLabel#empty { color: $muted; font-size: 11pt; padding: 28px; }

QFrame#card { background: $surface; border: 1px solid $border; border-radius: 18px; }
QFrame#hero { background: qlineargradient(x1:0, y1:0, x2:1, y2:1, stop:0 #5b21b6, stop:0.55 #a21caf, stop:1 #f43f5e); border: 0; border-radius: 22px; }
QLabel#heroTitle { color: white; font-size: 22pt; font-weight: 800; }
QLabel#heroText { color: rgba(255, 255, 255, 225); font-size: 11pt; }

QFrame#sidebar { background: qlineargradient(x1:0, y1:0, x2:0, y2:1, stop:0 $sidebar_top, stop:1 $sidebar_bottom); border: 0; }
QLabel#brandMark { background: qlineargradient(x1:0, y1:0, x2:1, y2:1, stop:0 #a78bfa, stop:1 #ec4899); border-radius: 14px; color: white; font-size: 18pt; font-weight: 800; }
QLabel#brandName { color: white; font-size: 17pt; font-weight: 800; }
QLabel#brandTag { color: #c4b5fd; font-size: 8pt; }
QLabel#navSection { color: #8b7fd1; font-size: 8pt; font-weight: 700; padding: 4px 8px; }
QLabel#navFooter { color: #8b7fd1; font-size: 8pt; padding: 4px 8px; }

QPushButton { background: qlineargradient(x1:0, y1:0, x2:1, y2:0, stop:0 $primary, stop:1 $accent); color: white; border: 0; border-radius: 12px; padding: 11px 20px; font-weight: 700; }
QPushButton:hover { background: qlineargradient(x1:0, y1:0, x2:1, y2:0, stop:0 $primary_dark, stop:1 #db2777); }
QPushButton:disabled { background: #d9d5ee; color: #f5f3ff; }
QPushButton#secondary { background: white; color: $primary_dark; border: 1.5px solid #ddd6fe; }
QPushButton#secondary:hover { background: #f5f3ff; }
QPushButton#danger { background: #fff1f2; color: $danger_text; border: 1.5px solid #fecdd3; }
QPushButton#danger:hover { background: $danger_bg; }
QPushButton#heroBtn { background: white; color: #6d28d9; padding: 12px 22px; }
QPushButton#heroBtn:hover { background: #f5f3ff; }
QPushButton#heroGhost { background: rgba(255, 255, 255, 40); color: white; border: 1.5px solid rgba(255, 255, 255, 130); padding: 12px 22px; }
QPushButton#heroGhost:hover { background: rgba(255, 255, 255, 75); }
QPushButton#nav { background: transparent; color: #ddd6fe; text-align: left; padding: 13px 16px; border: 0; border-radius: 13px; font-weight: 600; }
QPushButton#nav:hover { background: rgba(255, 255, 255, 28); }
QPushButton#nav:checked { background: qlineargradient(x1:0, y1:0, x2:1, y2:0, stop:0 #7c3aed, stop:1 #db2777); color: white; }
QPushButton#chip { background: white; color: $muted; border: 1.5px solid $border; border-radius: 12px; padding: 10px 16px; }
QPushButton#chip:hover { border-color: #c4b5fd; }
QPushButton#chip:checked { background: qlineargradient(x1:0, y1:0, x2:1, y2:0, stop:0 $primary, stop:1 $accent); color: white; border: 1.5px solid transparent; }
QPushButton#iconBtn { background: white; color: $primary_dark; border: 1.5px solid $border; padding: 9px 14px; }
QPushButton#iconBtn:hover { background: #f5f3ff; }

QLineEdit, QComboBox, QSpinBox, QTimeEdit, QDateEdit { background: white; color: $text; border: 1.5px solid $border; border-radius: 11px; padding: 7px 12px; min-height: 22px; selection-background-color: #ddd6fe; selection-color: $text; }
QLineEdit:focus, QComboBox:focus, QSpinBox:focus, QTimeEdit:focus, QDateEdit:focus { border: 1.5px solid $primary; }
QLineEdit:disabled, QComboBox:disabled, QSpinBox:disabled, QTimeEdit:disabled, QDateEdit:disabled { background: #f3f1fb; color: #a8a3c7; }
QComboBox QAbstractItemView { background: white; border: 1px solid $border; selection-background-color: #ede9fe; selection-color: $primary_dark; outline: 0; padding: 4px; }

QCheckBox { spacing: 10px; color: $text; }
QCheckBox::indicator { width: 18px; height: 18px; border-radius: 6px; border: 1.5px solid #c4b5fd; background: white; }
QCheckBox::indicator:checked { background: $primary; border: 1.5px solid $primary; }

QTableWidget { background: transparent; border: 0; outline: 0; gridline-color: transparent; }
QTableWidget::item { padding: 8px; border-bottom: 1px solid #f0edfb; }
QTableWidget::item:selected { background: #ede9fe; color: $text; }
QHeaderView { background: transparent; }
QHeaderView::section { background: #f5f3ff; color: $muted; border: 0; padding: 10px 8px; font-weight: 700; font-size: 9pt; }
QTableCornerButton::section { background: #f5f3ff; border: 0; }

QScrollArea { background: transparent; border: 0; }
QScrollArea > QWidget > QWidget { background: transparent; }
QScrollBar:vertical { background: transparent; width: 10px; margin: 2px; }
QScrollBar::handle:vertical { background: #d4cdf7; border-radius: 4px; min-height: 30px; }
QScrollBar::handle:vertical:hover { background: #b9aef0; }
QScrollBar::add-line:vertical, QScrollBar::sub-line:vertical { height: 0; }
QScrollBar::add-page:vertical, QScrollBar::sub-page:vertical { background: transparent; }
QScrollBar:horizontal { background: transparent; height: 10px; margin: 2px; }
QScrollBar::handle:horizontal { background: #d4cdf7; border-radius: 4px; min-width: 30px; }
QScrollBar::add-line:horizontal, QScrollBar::sub-line:horizontal { width: 0; }
QScrollBar::add-page:horizontal, QScrollBar::sub-page:horizontal { background: transparent; }
""")


def apply_theme(app) -> None:
    font = QFont()
    font.setFamilies(["Inter", "Segoe UI", "SF Pro Text", "Helvetica Neue", "Noto Sans", "Arial"])
    font.setPointSize(10)
    app.setFont(font)
    app.setStyleSheet(QSS.substitute(**PALETTE))


# ------------------------------------------------------------------------ ícones
def make_icon_pixmap(kind: str, color: str, size: int = 22) -> QPixmap:
    """Desenha um ícone de traço simples (caixa lógica de 22x22, nítido em telas HiDPI)."""
    scale = 2
    pm = QPixmap(size * scale, size * scale)
    pm.fill(Qt.GlobalColor.transparent)
    pm.setDevicePixelRatio(scale)
    p = QPainter(pm)
    p.setRenderHint(QPainter.RenderHint.Antialiasing)
    p.scale(size / 22, size / 22)
    pen = QPen(QColor(color), 1.8, Qt.PenStyle.SolidLine, Qt.PenCapStyle.RoundCap, Qt.PenJoinStyle.RoundJoin)
    p.setPen(pen)
    p.setBrush(Qt.BrushStyle.NoBrush)

    if kind == "dashboard":
        for x in (3.5, 12.5):
            for y in (3.5, 12.5):
                p.drawRoundedRect(QRectF(x, y, 6, 6), 2, 2)
    elif kind == "people":
        p.drawEllipse(QPointF(11, 7), 3.6, 3.6)
        p.drawArc(QRectF(4.2, 12.2, 13.6, 13.6), 0, 180 * 16)
    elif kind == "calendar":
        p.drawRoundedRect(QRectF(3.5, 5, 15, 13.5), 3, 3)
        p.drawLine(QPointF(3.5, 9.6), QPointF(18.5, 9.6))
        p.drawLine(QPointF(7.5, 3), QPointF(7.5, 6.6))
        p.drawLine(QPointF(14.5, 3), QPointF(14.5, 6.6))
    elif kind == "flag":
        p.drawLine(QPointF(6, 3.5), QPointF(6, 19))
        p.drawPolyline(QPolygonF([QPointF(6, 4.5), QPointF(17, 7.5), QPointF(6, 11)]))
    elif kind == "gear":
        p.drawEllipse(QPointF(11, 11), 3, 3)
        p.drawEllipse(QPointF(11, 11), 6.4, 6.4)
        for i in range(8):
            a = math.radians(i * 45)
            p.drawLine(QPointF(11 + 6.4 * math.cos(a), 11 + 6.4 * math.sin(a)),
                       QPointF(11 + 8.8 * math.cos(a), 11 + 8.8 * math.sin(a)))
    elif kind == "store":
        p.drawPolyline(QPolygonF([QPointF(3.5, 9), QPointF(11, 3.5), QPointF(18.5, 9)]))
        p.drawRoundedRect(QRectF(5, 9, 12, 9.5), 2, 2)
        p.drawLine(QPointF(9.5, 18.5), QPointF(9.5, 13.5))
        p.drawLine(QPointF(9.5, 13.5), QPointF(12.5, 13.5))
        p.drawLine(QPointF(12.5, 13.5), QPointF(12.5, 18.5))
    elif kind == "alert":
        p.drawPolygon(QPolygonF([QPointF(11, 3.5), QPointF(19.5, 18.5), QPointF(2.5, 18.5)]))
        p.drawLine(QPointF(11, 9), QPointF(11, 13))
        p.drawPoint(QPointF(11, 15.8))
    p.end()
    return pm


def nav_icon(kind: str) -> QIcon:
    icon = QIcon()
    icon.addPixmap(make_icon_pixmap(kind, "#c4b5fd"), QIcon.Mode.Normal, QIcon.State.Off)
    icon.addPixmap(make_icon_pixmap(kind, "#ffffff"), QIcon.Mode.Normal, QIcon.State.On)
    return icon


def brand_icon(size: int = 128) -> QIcon:
    pm = QPixmap(size, size)
    pm.fill(Qt.GlobalColor.transparent)
    p = QPainter(pm)
    p.setRenderHint(QPainter.RenderHint.Antialiasing)
    g = QLinearGradient(0, 0, size, size)
    g.setColorAt(0, QColor("#7c3aed"))
    g.setColorAt(1, QColor("#ec4899"))
    p.setPen(Qt.PenStyle.NoPen)
    p.setBrush(QBrush(g))
    p.drawRoundedRect(QRectF(0, 0, size, size), size * 0.26, size * 0.26)
    f = QFont()
    f.setBold(True)
    f.setPixelSize(int(size * 0.58))
    p.setFont(f)
    p.setPen(QColor("white"))
    p.drawText(QRectF(0, 0, size, size), int(Qt.AlignmentFlag.AlignCenter.value), "E")
    p.end()
    return QIcon(pm)
