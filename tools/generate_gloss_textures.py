#!/usr/bin/env python3
"""Generates the white-on-transparent Gloss background textures (tinted at runtime via ImageColor3).

Run from the package root:  python3 tools/generate_gloss_textures.py
Outputs 256x256 RGBA PNGs to Assets/UI/Effects/.
"""
import math
from pathlib import Path
from PIL import Image, ImageDraw, ImageFilter, ImageChops

OUT = Path(__file__).resolve().parents[1] / "Assets/UI/Effects"
SIZE, SS = 256, 4           # final size, supersampling factor
BIG = SIZE * SS
C = BIG / 2


def layer():
    return Image.new("L", (BIG, BIG), 0)


def finish(alpha, name):
    alpha = alpha.resize((SIZE, SIZE), Image.LANCZOS)
    img = Image.new("RGBA", (SIZE, SIZE), (255, 255, 255, 0))
    img.putalpha(alpha)
    img.save(OUT / name, optimize=True)
    return img


def radial(radius_fn):
    """Alpha layer where radius_fn(r in 0..1) gives 0..255."""
    px = layer()
    data = []
    for y in range(BIG):
        dy = (y + 0.5 - C) / C
        for x in range(BIG):
            dx = (x + 0.5 - C) / C
            data.append(int(max(0, min(255, radius_fn(math.hypot(dx, dy))))))
    px.putdata(data)
    return px


def polygon_points(sides, radius, rotation=0.0):
    return [(C + radius * math.cos(rotation + i * 2 * math.pi / sides),
             C + radius * math.sin(rotation + i * 2 * math.pi / sides)) for i in range(sides)]


def ring():
    # Glass bubble: faint body that brightens toward the rim, crisp rim, and an inner offset arc.
    body = radial(lambda r: 0 if r > 0.93 else 70 + 95 * (r ** 3))
    rim = layer()
    d = ImageDraw.Draw(rim)
    d.ellipse([C * 0.07, C * 0.07, C * 1.93, C * 1.93], outline=235, width=int(SS * 2.6))
    arc = layer()
    ImageDraw.Draw(arc).arc([C * 0.2, C * 0.18, C * 1.78, C * 1.76], 195, 300, fill=150, width=int(SS * 2.2))
    arc = arc.filter(ImageFilter.GaussianBlur(SS * 0.7))
    a = ImageChops.lighter(ImageChops.lighter(body, rim), arc)
    return finish(a, "bokeh-ring.png")


def hexagon():
    R = C * 0.9
    body = layer()
    ImageDraw.Draw(body).polygon(polygon_points(6, R, math.radians(15)), fill=125)
    # light falloff: brighter toward one corner, like the glass hexagons in the references
    grad = radial(lambda r: 255 - 90 * r)
    body = ImageChops.multiply(body, grad)
    rim = layer()
    pts = polygon_points(6, R, math.radians(15))
    ImageDraw.Draw(rim).line(pts + [pts[0]], fill=240, width=int(SS * 2.4), joint="curve")
    a = ImageChops.lighter(body, rim)
    return finish(a.filter(ImageFilter.GaussianBlur(SS * 0.45)), "bokeh-hex.png")


def tile():
    # Rounded glass tile with a halftone dot lattice (dot-matrix look).
    body = layer()
    ImageDraw.Draw(body).rounded_rectangle([C * 0.08, C * 0.08, C * 1.92, C * 1.92], radius=int(C * 0.5), fill=175)
    dots = layer()
    dd = ImageDraw.Draw(dots)
    pitch = BIG / 11
    for gy in range(14):
        for gx in range(14):
            cx, cy = gx * pitch + (pitch / 2 if gy % 2 else 0), gy * pitch
            dd.ellipse([cx - pitch * 0.22, cy - pitch * 0.22, cx + pitch * 0.22, cy + pitch * 0.22], fill=95)
    shaped = ImageChops.subtract(body, ImageChops.multiply(dots, body).point(lambda v: v * 0.5))
    rim = layer()
    ImageDraw.Draw(rim).rounded_rectangle([C * 0.08, C * 0.08, C * 1.92, C * 1.92], radius=int(C * 0.5), outline=170, width=int(SS * 2))
    a = ImageChops.lighter(shaped, rim)
    return finish(a.filter(ImageFilter.GaussianBlur(SS * 0.5)), "bokeh-tile.png")


def drop():
    # Raindrop on glass: clear centre, darker-edged rim weighted to the bottom, small specular highlight.
    body = radial(lambda r: 0 if r > 0.92 else 40 + 45 * (r ** 2))
    rim = layer()
    ImageDraw.Draw(rim).ellipse([C * 0.08, C * 0.08, C * 1.92, C * 1.92], outline=150, width=int(SS * 3))
    bottom = layer()
    ImageDraw.Draw(bottom).arc([C * 0.08, C * 0.08, C * 1.92, C * 1.92], 20, 160, fill=235, width=int(SS * 5))
    bottom = bottom.filter(ImageFilter.GaussianBlur(SS * 1.2))
    spec = layer()
    ImageDraw.Draw(spec).ellipse([C * 0.42, C * 0.3, C * 0.72, C * 0.52], fill=255)
    spec = spec.filter(ImageFilter.GaussianBlur(SS * 1.6))
    a = ImageChops.lighter(ImageChops.lighter(body, rim), ImageChops.lighter(bottom, spec))
    return finish(a, "bokeh-drop.png")


def haze():
    # Broad ambient glow used behind the shapes (the dark-to-lit gradients in the references).
    a = radial(lambda r: 0 if r >= 1 else 205 * math.exp(-(r * 2.15) ** 2))
    return finish(a, "bokeh-haze.png")


if __name__ == "__main__":
    OUT.mkdir(parents=True, exist_ok=True)
    for fn in (ring, hexagon, tile, drop, haze):
        fn()
        print("wrote", fn.__name__)
