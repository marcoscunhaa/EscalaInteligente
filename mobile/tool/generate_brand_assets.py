#!/usr/bin/env python3
"""Gera a identidade visual do Jornada 5x2 (logo + ícones Android/iOS).

Conceito: sete cápsulas formam o anel de uma semana. Cinco são azuis (dias de
trabalho) e duas são douradas (folga), com um "J" de linhas limpas ao centro.

Uso (na pasta `mobile`):
    python3 tool/generate_brand_assets.py

Requer: rsvg-convert (librsvg) e Pillow. Tudo é desenhado em SVG e renderizado
direto no tamanho final de cada arquivo, então nada é redimensionado depois.
"""
import io
import json
import math
import subprocess
from pathlib import Path

from PIL import Image

ROOT = Path(__file__).resolve().parent.parent
BRAND = ROOT / "assets" / "brand"
ANDROID_RES = ROOT / "native_icons" / "android" / "res"
IOS_SET = ROOT / "native_icons" / "ios" / "AppIcon.appiconset"

C = 512  # centro da tela 1024x1024
R = 300  # raio do anel de cápsulas
STROKE = 44
GAP_DEG = 16
START_DEG = 0.0
WORK_DAYS = 5


def _pt(angle_deg: float, radius: float = R):
    a = math.radians(angle_deg)
    return C + radius * math.cos(a), C + radius * math.sin(a)


def _pill(i: int, fill: str) -> str:
    span = 360 / 7
    a0 = START_DEG + i * span + GAP_DEG / 2
    a1 = START_DEG + (i + 1) * span - GAP_DEG / 2
    x0, y0 = _pt(a0)
    x1, y1 = _pt(a1)
    return (
        f'<path d="M{x0:.2f} {y0:.2f} A{R} {R} 0 0 1 {x1:.2f} {y1:.2f}" '
        f'fill="none" stroke="{fill}" stroke-width="{STROKE}" '
        f'stroke-linecap="round"/>'
    )


J_PATH = "M598 366 V580 C598 634 560 670 508 670 C468 670 436 648 422 614"


def emblem(scale: float = 1.0, mono: bool = False) -> str:
    """Anel semanal + monograma J. `scale` encolhe em torno do centro."""
    if mono:
        work, rest, jfill = "#FFFFFF", "#FFFFFF", "#FFFFFF"
        rest_opacity = 0.55
        decor = ""
        dot = ""
    else:
        work, rest, jfill = "url(#gBlue)", "url(#gGold)", "url(#gJ)"
        rest_opacity = 1
        decor = (
            f'<circle cx="{C}" cy="{C}" r="362" fill="none" stroke="#FFFFFF" '
            f'stroke-opacity="0.16" stroke-width="3"/>'
            f'<circle cx="{C}" cy="{C}" r="262" fill="#FFFFFF" fill-opacity="0.045" '
            f'stroke="#FFFFFF" stroke-opacity="0.10" stroke-width="2"/>'
        )
        dot = ""
    pills = "".join(_pill(i, work) for i in range(WORK_DAYS))
    pills += (
        f'<g opacity="{rest_opacity}">'
        + "".join(_pill(i, rest) for i in range(WORK_DAYS, 7))
        + "</g>"
    )
    j = (
        f'<path d="{J_PATH}" fill="none" stroke="{jfill}" stroke-width="48" '
        f'stroke-linecap="round" stroke-linejoin="round"/>'
    )
    return (
        f'<g transform="translate({C} {C}) scale({scale}) translate({-C} {-C})">'
        f"{decor}{pills}{j}{dot}</g>"
    )


DEFS = """
<defs>
  <linearGradient id="gBg" x1="0" y1="0" x2="1024" y2="1024" gradientUnits="userSpaceOnUse">
    <stop offset="0" stop-color="#1D4286"/>
    <stop offset="0.55" stop-color="#0E2447"/>
    <stop offset="1" stop-color="#060F1E"/>
  </linearGradient>
  <radialGradient id="gGlow" cx="440" cy="380" r="560" gradientUnits="userSpaceOnUse">
    <stop offset="0" stop-color="#3C73F2" stop-opacity="0.38"/>
    <stop offset="1" stop-color="#3C73F2" stop-opacity="0"/>
  </radialGradient>
  <linearGradient id="gBlue" x1="212" y1="212" x2="812" y2="812" gradientUnits="userSpaceOnUse">
    <stop offset="0" stop-color="#E4EDFF"/>
    <stop offset="1" stop-color="#5B8CFF"/>
  </linearGradient>
  <linearGradient id="gGold" x1="600" y1="212" x2="812" y2="420" gradientUnits="userSpaceOnUse">
    <stop offset="0" stop-color="#FBEBC5"/>
    <stop offset="1" stop-color="#D6A13A"/>
  </linearGradient>
  <linearGradient id="gJ" x1="420" y1="366" x2="580" y2="680" gradientUnits="userSpaceOnUse">
    <stop offset="0" stop-color="#FFFFFF"/>
    <stop offset="1" stop-color="#C9DAFF"/>
  </linearGradient>
</defs>
"""


def _svg(body: str) -> str:
    return (
        '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1024 1024" '
        f'width="1024" height="1024">{DEFS}{body}</svg>'
    )


BG_FULL = (
    '<rect width="1024" height="1024" fill="url(#gBg)"/>'
    '<rect width="1024" height="1024" fill="url(#gGlow)"/>'
)


def svg_full() -> str:
    """Ícone de página inteira (iOS aplica a máscara sozinho)."""
    return _svg(BG_FULL + emblem())


def svg_rounded() -> str:
    """Ícone com cantos arredondados e transparência (legado Android / app)."""
    clip = '<clipPath id="cr"><rect width="1024" height="1024" rx="232"/></clipPath>'
    return _svg(f'{clip}<g clip-path="url(#cr)">{BG_FULL}{emblem()}</g>')


def svg_background() -> str:
    return _svg(BG_FULL)


def svg_foreground() -> str:
    return _svg(emblem(scale=0.80))


def svg_monochrome() -> str:
    return _svg(emblem(scale=0.80, mono=True))


def render(svg: str, size: int, opaque: bool = False) -> Image.Image:
    out = subprocess.run(
        ["rsvg-convert", "-w", str(size), "-h", str(size), "-f", "png"],
        input=svg.encode(),
        stdout=subprocess.PIPE,
        check=True,
    ).stdout
    img = Image.open(io.BytesIO(out))
    return img.convert("RGB") if opaque else img.convert("RGBA")


def save(img: Image.Image, path: Path) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    img.save(path, optimize=True)


def main() -> None:
    # --- fontes vetoriais + PNGs do app -----------------------------------
    BRAND.mkdir(parents=True, exist_ok=True)
    (BRAND / "logo.svg").write_text(svg_rounded(), encoding="utf-8")
    save(render(svg_full(), 1024, opaque=True), BRAND / "icon_1024.png")
    save(render(svg_rounded(), 512), BRAND / "logo_app.png")

    # --- Android -----------------------------------------------------------
    densities = {"mdpi": 1, "hdpi": 1.5, "xhdpi": 2, "xxhdpi": 3, "xxxhdpi": 4}
    for name, factor in densities.items():
        d = ANDROID_RES / f"mipmap-{name}"
        save(render(svg_rounded(), round(48 * factor)), d / "ic_launcher.png")
        adaptive = round(108 * factor)
        save(render(svg_background(), adaptive), d / "ic_launcher_background.png")
        save(render(svg_foreground(), adaptive), d / "ic_launcher_foreground.png")
        save(render(svg_monochrome(), adaptive), d / "ic_launcher_monochrome.png")
    any_dpi = ANDROID_RES / "mipmap-anydpi-v26"
    any_dpi.mkdir(parents=True, exist_ok=True)
    (any_dpi / "ic_launcher.xml").write_text(
        '<?xml version="1.0" encoding="utf-8"?>\n'
        '<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">\n'
        '    <background android:drawable="@mipmap/ic_launcher_background"/>\n'
        '    <foreground android:drawable="@mipmap/ic_launcher_foreground"/>\n'
        '    <monochrome android:drawable="@mipmap/ic_launcher_monochrome"/>\n'
        "</adaptive-icon>\n",
        encoding="utf-8",
    )

    # --- iOS (sem canal alfa, como a App Store exige) ----------------------
    entries = [
        ("iphone", "20x20", 2, 40), ("iphone", "20x20", 3, 60),
        ("iphone", "29x29", 1, 29), ("iphone", "29x29", 2, 58), ("iphone", "29x29", 3, 87),
        ("iphone", "40x40", 2, 80), ("iphone", "40x40", 3, 120),
        ("iphone", "60x60", 2, 120), ("iphone", "60x60", 3, 180),
        ("ipad", "20x20", 1, 20), ("ipad", "20x20", 2, 40),
        ("ipad", "29x29", 1, 29), ("ipad", "29x29", 2, 58),
        ("ipad", "40x40", 1, 40), ("ipad", "40x40", 2, 80),
        ("ipad", "76x76", 1, 76), ("ipad", "76x76", 2, 152),
        ("ipad", "83.5x83.5", 2, 167),
        ("ios-marketing", "1024x1024", 1, 1024),
    ]
    images, rendered = [], {}
    for idiom, size, scale, px in entries:
        fname = f"Icon-App-{size}@{scale}x.png"
        if fname not in rendered:
            rendered[fname] = px
            save(render(svg_full(), px, opaque=True), IOS_SET / fname)
        images.append(
            {"size": size, "idiom": idiom, "filename": fname, "scale": f"{scale}x"}
        )
    (IOS_SET / "Contents.json").write_text(
        json.dumps(
            {"images": images, "info": {"version": 1, "author": "xcode"}}, indent=2
        )
        + "\n",
        encoding="utf-8",
    )
    print("Logo e ícones gerados em assets/brand e native_icons.")


if __name__ == "__main__":
    main()
