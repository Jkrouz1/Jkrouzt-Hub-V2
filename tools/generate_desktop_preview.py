"""Renders Assets/Previews/style-desktop.png: an ILLUSTRATIVE picture of the Desktop style for the style selector.

It is drawn from the same layout constants and default-theme colors as UI/Styles/Desktop.luau, not captured in-game. Replace the
PNG with a real screenshot of the same size whenever one is available; the selector only needs the file name to stay the same.
Usage: python3 tools/generate_desktop_preview.py   (requires Pillow)
"""
from pathlib import Path
from PIL import Image, ImageDraw, ImageFont, ImageFilter

OUT = Path(__file__).resolve().parents[1] / "Assets" / "Previews" / "style-desktop.png"
S = 2                      # supersampling
W, H = 1600, 940
BG, SURFACE, SURFACE2, SURFACE3 = (9, 10, 13), (17, 19, 23), (21, 24, 29), (27, 31, 37)
BORDER, MUTED, FAINT, TEXT = (66, 72, 84), (158, 165, 178), (100, 108, 121), (243, 245, 249)
ACCENT, WASH, SUCCESS = (116, 159, 255), (34, 45, 69), (104, 216, 150)
FONT_DIR = Path("/usr/share/fonts/truetype/dejavu")
def font(size, bold=False):
    name = "DejaVuSans-Bold.ttf" if bold else "DejaVuSans.ttf"
    return ImageFont.truetype(str(FONT_DIR / name), size * S)

img = Image.new("RGB", (W * S, H * S), (12, 14, 19))
d = ImageDraw.Draw(img)
# soft scene behind the window (stands in for the game view)
for y in range(H * S):
    t = y / (H * S)
    d.line([(0, y), (W * S, y)], fill=(int(14 + 14 * t), int(17 + 12 * t), int(26 + 16 * t)))

def rr(box, r, fill=None, outline=None, width=1):
    x0, y0, x1, y1 = [v * S for v in box]
    d.rounded_rectangle([x0, y0, x1, y1], radius=r * S, fill=fill, outline=outline, width=width * S)
def text(xy, s, f, fill, anchor="la"):
    d.text((xy[0] * S, xy[1] * S), s, font=f, fill=fill, anchor=anchor)

# window with shadow
wx, wy, ww, wh = 64, 58, 1472, 824
shadow = Image.new("RGBA", img.size, (0, 0, 0, 0))
ImageDraw.Draw(shadow).rounded_rectangle([(wx - 6) * S, (wy + 10) * S, (wx + ww + 6) * S, (wy + wh + 18) * S], radius=28 * S, fill=(0, 0, 0, 150))
shadow = shadow.filter(ImageFilter.GaussianBlur(22 * S))
img.paste(shadow, (0, 0), shadow)
d = ImageDraw.Draw(img)
rr((wx, wy, wx + ww, wy + wh), 22, fill=SURFACE, outline=BORDER, width=1)

STRIP, TOOL, STATUS = 58, 64, 34
# strip
rr((wx, wy, wx + ww, wy + STRIP + 22), 22, fill=BG)
d.rectangle([wx * S, (wy + STRIP) * S, (wx + ww) * S, (wy + STRIP + 22) * S], fill=BG)
# toolbar + body
d.rectangle([wx * S, (wy + STRIP) * S, (wx + ww) * S, (wy + STRIP + TOOL) * S], fill=SURFACE2)
d.line([(wx * S, (wy + STRIP + TOOL) * S), ((wx + ww) * S, (wy + STRIP + TOOL) * S)], fill=(52, 58, 69), width=S)
# brand
rr((wx + 16, wy + 12, wx + 52, wy + 48), 10, fill=WASH, outline=ACCENT, width=1)
text((wx + 34, wy + 30), "J", font(20, True), ACCENT, "mm")
# tabs
tabs = [("Script Center", True), ("Supported Games", False), ("Keybinds", False), ("Effects", False)]
x = wx + 72
for name, active in tabs:
    tw, th, ty = 218, 46, wy + STRIP - 46
    if active:
        rr((x, ty, x + tw, ty + th + 14), 12, fill=SURFACE2)
        d.rectangle([x * S, (ty + th) * S, (x + tw) * S, (ty + th + 14) * S], fill=SURFACE2)
        glow = Image.new("RGBA", img.size, (0, 0, 0, 0))
        gd = ImageDraw.Draw(glow)
        for i in range(34):
            a = int(70 * (1 - i / 34))
            gd.rectangle([(x + 6) * S, (ty + i) * S, (x + tw - 6) * S, (ty + i + 1) * S], fill=(ACCENT[0], ACCENT[1], ACCENT[2], a))
        img.paste(glow, (0, 0), glow)
        d = ImageDraw.Draw(img)
        rr((x + 14, ty, x + tw - 14, ty + 3), 2, fill=ACCENT)
    tint = ACCENT if active else FAINT
    rr((x + 16, ty + 15, x + 32, ty + 31), 4, outline=tint, width=2)
    text((x + 44, ty + 23), name, font(15, active), TEXT if active else MUTED, "lm")
    if active:
        cx, cy = x + tw - 22, ty + 23
        d.line([((cx - 5) * S, (cy - 5) * S), ((cx + 5) * S, (cy + 5) * S)], fill=MUTED, width=2 * S)
        d.line([((cx - 5) * S, (cy + 5) * S), ((cx + 5) * S, (cy - 5) * S)], fill=MUTED, width=2 * S)
    x += tw + 3
# plus
px, py = x + 10, wy + 18
d.line([((px - 8) * S, py * S + 8 * S), ((px + 8) * S, py * S + 8 * S)], fill=MUTED, width=2 * S)
d.line([(px * S, (py + 0) * S), (px * S, (py + 16) * S)], fill=MUTED, width=2 * S)
# caption buttons
cxs = [wx + ww - 118, wx + ww - 74, wx + ww - 30]
cy = wy + 29
d.line([((cxs[0] - 8) * S, cy * S), ((cxs[0] + 8) * S, cy * S)], fill=MUTED, width=2 * S)
rr((cxs[1] - 7, cy - 7, cxs[1] + 7, cy + 7), 2, outline=MUTED, width=2)
for sgn in (1, -1):
    d.line([((cxs[2] - 7) * S, (cy - 7 * sgn) * S), ((cxs[2] + 7) * S, (cy + 7 * sgn) * S)], fill=MUTED, width=2 * S)
# omnibox
ox0, ox1 = wx + 300, wx + ww - 300
rr((ox0, wy + STRIP + 13, ox1, wy + STRIP + 51), 19, fill=SURFACE, outline=(52, 58, 69), width=1)
d.ellipse([(ox0 + 20) * S, (wy + STRIP + 25) * S, (ox0 + 34) * S, (wy + STRIP + 39) * S], outline=FAINT, width=2 * S)
d.line([((ox0 + 33) * S, (wy + STRIP + 38) * S), ((ox0 + 39) * S, (wy + STRIP + 44) * S)], fill=FAINT, width=2 * S)
text((ox0 + 52, wy + STRIP + 32), "Search all features...", font(15), FAINT, "lm")
text((ox1 - 20, wy + STRIP + 32), "jkrouzt://script-center", font(13), FAINT, "rm")
# settings button (sliders)
sx, sy = wx + ww - 52, wy + STRIP + 32
rr((sx - 20, sy - 20, sx + 20, sy + 20), 11, fill=SURFACE3, outline=(52, 58, 69), width=1)
for i, (off, knob) in enumerate(((-8, 5), (0, -6), (8, 1))):
    d.line([((sx - 10) * S, (sy + off) * S), ((sx + 10) * S, (sy + off) * S)], fill=MUTED, width=2 * S)
    d.ellipse([(sx + knob - 4) * S, (sy + off - 4) * S, (sx + knob + 4) * S, (sy + off + 4) * S], fill=MUTED)
# page: heading + rows
bx, by = wx + 30, wy + STRIP + TOOL + 28
text((bx, by), "SCRIPT CENTER", font(17, True), TEXT)
text((bx, by + 24), "Curated scripts, ready to run.", font(13), MUTED)
rows = [("Infinite Yield", "Command console for movement and utilities.", True),
        ("Dex Explorer", "Browse and inspect the game's instance tree.", False),
        ("SimpleSpy", "Watch remote calls as they happen.", True),
        ("Cobalt", "Capture and replay network traffic.", False)]
ry = by + 64
for title, desc, on in rows:
    rr((bx, ry, wx + ww - 30, ry + 82), 14, fill=SURFACE2, outline=(44, 49, 58), width=1)
    if on: rr((bx, ry + 24, bx + 4, ry + 58), 2, fill=ACCENT)
    rr((bx + 18, ry + 21, bx + 58, ry + 61), 11, fill=WASH if on else SURFACE, outline=ACCENT if on else (52, 58, 69), width=1)
    text((bx + 38, ry + 41), title[0], font(16, True), ACCENT if on else FAINT, "mm")
    text((bx + 76, ry + 28), title, font(16, True), TEXT)
    text((bx + 76, ry + 54), desc, font(13), MUTED)
    tx1 = wx + ww - 30 - 24
    rr((tx1 - 62, ry + 27, tx1, ry + 55), 14, fill=ACCENT if on else (44, 49, 58))
    kx = tx1 - 15 if on else tx1 - 47
    d.ellipse([(kx - 10) * S, (ry + 41 - 10) * S, (kx + 10) * S, (ry + 41 + 10) * S], fill=(243, 245, 249))
    ry += 96
# status bar
sb0 = wy + wh - STATUS
d.rectangle([wx * S, sb0 * S, (wx + ww) * S, (wy + wh - 22) * S], fill=BG)
rr((wx, wy + wh - 40, wx + ww, wy + wh), 22, fill=BG)
d.rectangle([(wx + 1) * S, (wy + wh - 40) * S, (wx + ww - 1) * S, (sb0 - 1) * S], fill=SURFACE)  # keep the page colour above the bar
d.rectangle([wx * S, sb0 * S, (wx + ww) * S, (sb0 + 1) * S], fill=(52, 58, 69))
d.ellipse([(wx + 16) * S, (sb0 + 12) * S, (wx + 24) * S, (sb0 + 20) * S], fill=SUCCESS)
text((wx + 34, sb0 + 17), "Ready   ·   2 features active", font(12), MUTED, "lm")
text((wx + ww - 36, sb0 + 17), "RightShift shows or hides the hub   ·   Desktop 1.0.0", font(12), FAINT, "rm")

img = img.resize((W, H), Image.LANCZOS)
OUT.parent.mkdir(parents=True, exist_ok=True)
img.save(OUT, optimize=True)
print("wrote", OUT, OUT.stat().st_size, "bytes")
