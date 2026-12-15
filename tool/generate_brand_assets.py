"""Generates MediaPro brand assets from one geometry definition.

The geometry matches lib/core/widgets/brand_mark.dart (unit square, rounded
triangles). Outputs:
  assets/branding/mediapro_mark.svg            colour mark, master
  assets/branding/mediapro_mark_mono.svg       single-colour mark
  assets/branding/mediapro_icon.svg            mark on app-icon background
  assets/branding/mediapro_icon_512.png        store / README icon
  android/app/src/main/res/drawable/ic_launcher_foreground.xml   adaptive fg
  android/app/src/main/res/drawable/ic_launcher_monochrome.xml   themed icon
  android/app/src/main/res/drawable/splash_mark.xml               splash mark
  android/app/src/main/res/mipmap-anydpi-v26/ic_launcher(.round).xml
  android/app/src/main/res/mipmap-*/ic_launcher(_round).png        API 24-25

Run from the project root:  python tool/generate_brand_assets.py
Requires Pillow.
"""

from __future__ import annotations

import math
from pathlib import Path

from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parent.parent
RES = ROOT / "android/app/src/main/res"
BRAND = ROOT / "assets/branding"

BACKGROUND = "#080D1A"
GRADIENT = ["#24B5FF", "#168BFF", "#1A4FD8"]

# Unit-square geometry (same numbers as brand_mark.dart).
OUTER = ([(0.14, 0.08), (0.14, 0.92), (0.94, 0.50)], 0.13)
INNER = ([(0.32, 0.33), (0.32, 0.67), (0.64, 0.50)], 0.045)
GLYPH = ([(0.39, 0.415), (0.39, 0.585), (0.55, 0.50)], 0.02)


def corners(points, radius):
    """Yields (start, control, end) for each rounded corner."""
    n = len(points)
    for i in range(n):
        px, py = points[i - 1]
        cx, cy = points[i]
        nx, ny = points[(i + 1) % n]
        dp = math.hypot(px - cx, py - cy)
        dn = math.hypot(nx - cx, ny - cy)
        r = min(radius, dp / 2, dn / 2)
        start = (cx + (px - cx) / dp * r, cy + (py - cy) / dp * r)
        end = (cx + (nx - cx) / dn * r, cy + (ny - cy) / dn * r)
        yield start, (cx, cy), end


def path_data(shape, scale, ox, oy):
    """SVG / VectorDrawable path data with quadratic corners."""
    pts, radius = shape
    f = lambda p: f"{ox + p[0] * scale:.3f},{oy + p[1] * scale:.3f}"
    parts = []
    for i, (s, c, e) in enumerate(corners(pts, radius)):
        parts.append(("M" if i == 0 else "L") + f(s))
        parts.append("Q" + f(c) + " " + f(e))
    return " ".join(parts) + " Z"


def polygon(shape, scale, ox, oy, steps=24):
    """Flattened polygon for raster drawing."""
    pts, radius = shape
    out = []
    for s, c, e in corners(pts, radius):
        for k in range(steps + 1):
            t = k / steps
            x = (1 - t) ** 2 * s[0] + 2 * (1 - t) * t * c[0] + t**2 * e[0]
            y = (1 - t) ** 2 * s[1] + 2 * (1 - t) * t * c[1] + t**2 * e[1]
            out.append((ox + x * scale, oy + y * scale))
    return out


def hex_rgb(h):
    h = h.lstrip("#")
    return tuple(int(h[i : i + 2], 16) for i in (0, 2, 4))


# ---------------------------------------------------------------- SVG masters
def svg_mark(mono: str | None, size=256, bg: str | None = None, mark_scale=1.0):
    s = size * mark_scale
    ox = (size - s) / 2 - 0.04 * s  # optical centring of the triangle
    oy = (size - s) / 2
    ring = path_data(OUTER, s, ox, oy) + " " + path_data(INNER, s, ox, oy)
    glyph = path_data(GLYPH, s, ox, oy)
    fill = mono or "url(#g)"
    defs = (
        ""
        if mono
        else f"""  <defs>
    <linearGradient id="g" x1="0" y1="0" x2="1" y2="1">
      <stop offset="0" stop-color="{GRADIENT[0]}"/>
      <stop offset="0.5" stop-color="{GRADIENT[1]}"/>
      <stop offset="1" stop-color="{GRADIENT[2]}"/>
    </linearGradient>
  </defs>
"""
    )
    background = (
        f'  <rect width="{size}" height="{size}" rx="{size * 0.22:.1f}" fill="{bg}"/>\n'
        if bg
        else ""
    )
    return f"""<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {size} {size}" width="{size}" height="{size}">
  <title>MediaPro</title>
{defs}{background}  <path fill-rule="evenodd" fill="{fill}" d="{ring}"/>
  <path fill="{mono or '#FFFFFF'}" d="{glyph}"/>
</svg>
"""


# --------------------------------------------------------- Vector drawables
def vector(size_dp, mark_size, mono=False, viewport=108):
    ox = (viewport - mark_size) / 2 - 0.04 * mark_size
    oy = (viewport - mark_size) / 2
    ring = path_data(OUTER, mark_size, ox, oy) + " " + path_data(INNER, mark_size, ox, oy)
    glyph = path_data(GLYPH, mark_size, ox, oy)
    if mono:
        # Themed icons: the system tints the alpha mask; ring and glyph are
        # separated by the transparent inner gap.
        ring_fill = 'android:fillColor="#FFFFFFFF"'
        ring_extra = ""
    else:
        ring_fill = ""
        x1, y1 = ox, oy
        x2, y2 = ox + mark_size, oy + mark_size
        ring_extra = f"""
        <aapt:attr name="android:fillColor">
            <gradient
                android:type="linear"
                android:startX="{x1:.2f}" android:startY="{y1:.2f}"
                android:endX="{x2:.2f}" android:endY="{y2:.2f}">
                <item android:offset="0" android:color="#FF{GRADIENT[0][1:]}"/>
                <item android:offset="0.5" android:color="#FF{GRADIENT[1][1:]}"/>
                <item android:offset="1" android:color="#FF{GRADIENT[2][1:]}"/>
            </gradient>
        </aapt:attr>
    """
    return f"""<?xml version="1.0" encoding="utf-8"?>
<!-- Generated by tool/generate_brand_assets.py. Do not edit by hand. -->
<vector xmlns:android="http://schemas.android.com/apk/res/android"
    xmlns:aapt="http://schemas.android.com/aapt"
    android:width="{size_dp}dp"
    android:height="{size_dp}dp"
    android:viewportWidth="{viewport}"
    android:viewportHeight="{viewport}">
    <path
        android:fillType="evenOdd"
        {ring_fill}
        android:pathData="{ring}">{ring_extra}</path>
    <path
        android:fillColor="#FFFFFFFF"
        android:pathData="{glyph}"/>
</vector>
"""


ADAPTIVE = """<?xml version="1.0" encoding="utf-8"?>
<!-- Generated by tool/generate_brand_assets.py. -->
<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">
    <background android:drawable="@color/ic_launcher_background"/>
    <foreground android:drawable="@drawable/ic_launcher_foreground"/>
    <monochrome android:drawable="@drawable/ic_launcher_monochrome"/>
</adaptive-icon>
"""

COLORS = f"""<?xml version="1.0" encoding="utf-8"?>
<resources>
    <color name="ic_launcher_background">{BACKGROUND}</color>
    <color name="splash_background">{BACKGROUND}</color>
</resources>
"""


# ------------------------------------------------------------- Raster icons
def raster_icon(px, round_icon=False, full_bleed=False):
    ss = 4  # supersampling factor
    n = px * ss
    img = Image.new("RGBA", (n, n), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    bg = hex_rgb(BACKGROUND) + (255,)
    if full_bleed:
        d.rectangle([0, 0, n, n], fill=bg)
    elif round_icon:
        inset = n * 0.04
        d.ellipse([inset, inset, n - inset, n - inset], fill=bg)
    else:
        inset = n * 0.06
        d.rounded_rectangle([inset, inset, n - inset, n - inset], radius=n * 0.2, fill=bg)

    s = n * 0.62
    ox = (n - s) / 2 - 0.04 * s
    oy = (n - s) / 2

    # Gradient ring: draw a gradient square, mask it with the ring shape.
    mask = Image.new("L", (n, n), 0)
    md = ImageDraw.Draw(mask)
    md.polygon(polygon(OUTER, s, ox, oy), fill=255)
    md.polygon(polygon(INNER, s, ox, oy), fill=0)
    grad = Image.new("RGBA", (n, n))
    stops = [hex_rgb(c) for c in GRADIENT]
    gp = grad.load()
    for y in range(n):
        for x in range(0, n, 1):
            t = (x + y) / (2 * n)
            if t < 0.5:
                a, b, u = stops[0], stops[1], t / 0.5
            else:
                a, b, u = stops[1], stops[2], (t - 0.5) / 0.5
            gp[x, y] = tuple(int(a[i] + (b[i] - a[i]) * u) for i in range(3)) + (255,)
    img.paste(grad, (0, 0), mask)
    d = ImageDraw.Draw(img)
    d.polygon(polygon(GLYPH, s, ox, oy), fill=(255, 255, 255, 255))
    return img.resize((px, px), Image.LANCZOS)


def main():
    BRAND.mkdir(parents=True, exist_ok=True)
    (BRAND / "mediapro_mark.svg").write_text(svg_mark(None), encoding="utf-8")
    (BRAND / "mediapro_mark_mono.svg").write_text(svg_mark("#FFFFFF"), encoding="utf-8")
    (BRAND / "mediapro_icon.svg").write_text(
        svg_mark(None, bg=BACKGROUND, mark_scale=0.62), encoding="utf-8"
    )

    drawable = RES / "drawable"
    drawable.mkdir(exist_ok=True)
    # Adaptive icon: 108 dp canvas, keep the mark inside the 66 dp safe zone.
    (drawable / "ic_launcher_foreground.xml").write_text(vector(108, 60), encoding="utf-8")
    (drawable / "ic_launcher_monochrome.xml").write_text(vector(108, 60, mono=True), encoding="utf-8")
    # Splash: Android 12+ masks the icon to a circle (160 dp area of 240 dp).
    (drawable / "splash_mark.xml").write_text(vector(240, 130, viewport=240), encoding="utf-8")

    anydpi = RES / "mipmap-anydpi-v26"
    anydpi.mkdir(exist_ok=True)
    (anydpi / "ic_launcher.xml").write_text(ADAPTIVE, encoding="utf-8")
    (anydpi / "ic_launcher_round.xml").write_text(ADAPTIVE, encoding="utf-8")
    (RES / "values" / "colors.xml").write_text(COLORS, encoding="utf-8")

    for folder, px in {"mdpi": 48, "hdpi": 72, "xhdpi": 96, "xxhdpi": 144, "xxxhdpi": 192}.items():
        out = RES / f"mipmap-{folder}"
        out.mkdir(exist_ok=True)
        raster_icon(px).save(out / "ic_launcher.png", optimize=True)
        raster_icon(px, round_icon=True).save(out / "ic_launcher_round.png", optimize=True)

    raster_icon(512, full_bleed=True).save(BRAND / "mediapro_icon_512.png", optimize=True)
    print("Brand assets generated.")


if __name__ == "__main__":
    main()
