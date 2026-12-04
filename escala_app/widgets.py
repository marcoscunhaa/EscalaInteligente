"""Componentes visuais reutilizáveis: células ricas de tabela, cartões e lista de alertas."""
from __future__ import annotations

from PySide6.QtCore import QRectF, QSize, Qt
from PySide6.QtGui import QBrush, QColor, QFont, QFontMetrics, QLinearGradient, QPainter, QPen
from PySide6.QtWidgets import (QFrame, QGraphicsDropShadowEffect, QHBoxLayout, QLabel,
                               QScrollArea, QStyle, QStyledItemDelegate, QVBoxLayout, QWidget)

from .rules import Alert
from .theme import PALETTE as P
from .theme import make_icon_pixmap

ROLE_EMP = 256      # dict do funcionário
ROLE_EXTRA = 257    # texto auxiliar
ROLE_TONE = 258     # "ok" | "warn" | "muted"
ROLE_STATE = 259    # "work" | "off" | "closed" | "none"
ROLE_LINE = 260     # linha extra à direita na lista (horários)

AVATARS = [("#7c3aed", "#c026d3"), ("#0ea5e9", "#6366f1"), ("#10b981", "#06b6d4"),
           ("#f59e0b", "#f43f5e"), ("#ec4899", "#8b5cf6"), ("#14b8a6", "#3b82f6")]
TONES = {"ok": P["success_text"], "warn": P["warn_text"], "muted": P["muted"]}
DAY_STATES = {
    "work": ("#d1fae5", "#047857"), "off": ("#ede9fe", "#6d28d9"),
    "closed": ("#ffe4e6", "#be123c"), "none": ("#f3f4f8", "#9a97b5"),
}


def _flags(*fl) -> int:
    v = 0
    for f in fl:
        v |= f.value
    return v


LEFT_VCENTER = _flags(Qt.AlignmentFlag.AlignLeft, Qt.AlignmentFlag.AlignVCenter)
RIGHT_VCENTER = _flags(Qt.AlignmentFlag.AlignRight, Qt.AlignmentFlag.AlignVCenter)
CENTER = _flags(Qt.AlignmentFlag.AlignCenter)


def initials(name: str) -> str:
    parts = name.split()
    if not parts:
        return "?"
    return (parts[0][0] + (parts[-1][0] if len(parts) > 1 else "")).upper()


def _text(painter, rect, text, font, color, flags=LEFT_VCENTER):
    painter.setFont(font)
    painter.setPen(QColor(color))
    elided = QFontMetrics(font).elidedText(text, Qt.TextElideMode.ElideRight, max(int(rect.width()), 1))
    painter.drawText(rect, flags, elided)


class EmployeeDelegate(QStyledItemDelegate):
    """Célula única do funcionário: avatar, nome e demais dados (função, loja, horários)."""

    def __init__(self, parent=None, mode: str = "list"):
        super().__init__(parent)
        self.mode = mode  # "list" (cadastro) ou "week" (escala)

    def sizeHint(self, option, index):
        return QSize(200, 84 if self.mode == "list" else 76)

    def paint(self, painter, option, index):
        e = index.data(ROLE_EMP)
        if not isinstance(e, dict):
            return super().paint(painter, option, index)
        painter.save()
        painter.setRenderHint(QPainter.RenderHint.Antialiasing)
        r = QRectF(option.rect).adjusted(4, 4, -4, -4)
        selected = bool(option.state & QStyle.StateFlag.State_Selected)
        hover = bool(option.state & QStyle.StateFlag.State_MouseOver)
        painter.setPen(QPen(QColor("#c4b5fd" if selected else P["border"]), 1.2))
        painter.setBrush(QColor("#f5f0ff" if selected else ("#fbfaff" if hover else "#ffffff")))
        painter.drawRoundedRect(r, 14, 14)

        size = 46 if self.mode == "list" else 40
        av = QRectF(r.left() + 14, r.center().y() - size / 2, size, size)
        c1, c2 = AVATARS[sum(map(ord, e["name"])) % len(AVATARS)]
        grad = QLinearGradient(av.topLeft(), av.bottomRight())
        grad.setColorAt(0, QColor(c1))
        grad.setColorAt(1, QColor(c2))
        painter.setPen(Qt.PenStyle.NoPen)
        painter.setBrush(QBrush(grad))
        painter.drawEllipse(av)
        f = QFont(option.font)
        f.setBold(True)
        f.setPointSizeF(11 if self.mode == "list" else 10)
        painter.setFont(f)
        painter.setPen(QColor("white"))
        painter.drawText(av, CENTER, initials(e["name"]))

        name_f = QFont(option.font)
        name_f.setBold(True)
        name_f.setPointSizeF(11)
        sub_f = QFont(option.font)
        sub_f.setPointSizeF(9)
        x = av.right() + 14
        extra = index.data(ROLE_EXTRA) or ""
        tone = TONES.get(index.data(ROLE_TONE) or "muted", P["muted"])
        sub = f'{e["role"]} · {e["store"]}'

        if self.mode == "list":
            right_w = 260 if r.width() > 680 else 0
            w = r.right() - x - 16 - right_w
            cy = r.center().y()
            _text(painter, QRectF(x, cy - 21, w, 20), e["name"], name_f, P["text"])
            _text(painter, QRectF(x, cy + 1, w, 18), sub, sub_f, P["muted"])
            if right_w:
                rx = r.right() - 16 - right_w
                _text(painter, QRectF(rx, cy - 21, right_w, 20), index.data(ROLE_LINE) or "",
                      sub_f, P["text"], RIGHT_VCENTER)
                _text(painter, QRectF(rx, cy + 1, right_w, 18), extra, sub_f, tone, RIGHT_VCENTER)
        else:
            w = r.right() - x - 10
            cy = r.center().y()
            _text(painter, QRectF(x, cy - 25, w, 20), e["name"], name_f, P["text"])
            _text(painter, QRectF(x, cy - 5, w, 18), sub, sub_f, P["muted"])
            _text(painter, QRectF(x, cy + 13, w, 18), extra, sub_f, tone)
        painter.restore()


class DayDelegate(QStyledItemDelegate):
    """Célula de dia da semana desenhada como uma pílula colorida."""

    def sizeHint(self, option, index):
        return QSize(90, 76)

    def paint(self, painter, option, index):
        state = index.data(ROLE_STATE) or "none"
        text = index.data(ROLE_EXTRA) or ""
        bg, fg = DAY_STATES.get(state, DAY_STATES["none"])
        painter.save()
        painter.setRenderHint(QPainter.RenderHint.Antialiasing)
        r = QRectF(option.rect)
        pill = QRectF(r.left() + 6, r.center().y() - 18, r.width() - 12, 36)
        painter.setPen(Qt.PenStyle.NoPen)
        painter.setBrush(QColor(bg))
        painter.drawRoundedRect(pill, 12, 12)
        f = QFont(option.font)
        f.setBold(True)
        f.setPointSizeF(9)
        _text(painter, QRectF(pill).adjusted(6, 0, -6, 0), text, f, fg, CENTER)
        painter.restore()


class StatCard(QFrame):
    """Cartão de indicador: ícone colorido, valor grande e legenda."""

    def __init__(self, kind: str, color: str, tint: str, title: str):
        super().__init__()
        self.setObjectName("card")
        self.setMinimumHeight(112)
        h = QHBoxLayout(self)
        h.setContentsMargins(20, 18, 20, 18)
        h.setSpacing(16)
        icon = QLabel()
        icon.setFixedSize(52, 52)
        icon.setAlignment(Qt.AlignmentFlag.AlignCenter)
        icon.setStyleSheet(f"background: {tint}; border-radius: 16px;")
        icon.setPixmap(make_icon_pixmap(kind, color, 26))
        col = QVBoxLayout()
        col.setSpacing(0)
        self.value = QLabel("0")
        self.value.setObjectName("statValue")
        self.title = QLabel(title)
        self.title.setObjectName("statTitle")
        self.caption = QLabel("")
        self.caption.setObjectName("statCaption")
        for w in (self.value, self.title, self.caption):
            col.addWidget(w)
        h.addWidget(icon)
        h.addLayout(col, 1)
        shadow = QGraphicsDropShadowEffect(self)
        shadow.setBlurRadius(28)
        shadow.setOffset(0, 6)
        shadow.setColor(QColor(124, 58, 237, 40))
        self.setGraphicsEffect(shadow)

    def set(self, value: str, caption: str = "") -> None:
        self.value.setText(value)
        self.caption.setText(caption)


ALERT_STYLES = {
    "warn": (P["warn_bg"], P["warn_text"], P["warn"]),
    "info": (P["info_bg"], P["info_text"], P["cyan"]),
    "ok": (P["success_bg"], P["success_text"], P["success"]),
}


class AlertsPanel(QScrollArea):
    """Lista rolável de alertas coloridos (atenção, informação e tudo certo)."""

    def __init__(self):
        super().__init__()
        self.setWidgetResizable(True)
        self.setFrameShape(QFrame.Shape.NoFrame)
        self.viewport().setAutoFillBackground(False)
        inner = QWidget()
        inner.setAutoFillBackground(False)
        self.lay = QVBoxLayout(inner)
        self.lay.setContentsMargins(0, 0, 6, 0)
        self.lay.setSpacing(8)
        self.setWidget(inner)

    def set_alerts(self, alerts: list[Alert], empty_text: str, empty_kind: str = "ok") -> None:
        while self.lay.count():
            item = self.lay.takeAt(0)
            if item.widget():
                item.widget().deleteLater()
        rows = [(a.level, a.text) for a in alerts] or [(empty_kind, empty_text)]
        for level, text in rows:
            bg, fg, bar = ALERT_STYLES[level]
            lab = QLabel(text)
            lab.setWordWrap(True)
            lab.setStyleSheet(f"background: {bg}; color: {fg}; border-left: 4px solid {bar}; "
                              "border-radius: 8px; padding: 9px 12px;")
            self.lay.addWidget(lab)
        self.lay.addStretch()
