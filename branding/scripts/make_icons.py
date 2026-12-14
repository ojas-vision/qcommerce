"""Draws the Ojas app icon at every size the Flutter app needs, from the same shapes as
branding/ojas-logo.svg (a 64x64 design). Run from the repo root:  python branding/scripts/make_icons.py
Needs Pillow (pip install pillow)."""
from pathlib import Path
from PIL import Image, ImageDraw

GREEN, LIME, PULP, LEAF = (11, 107, 58), (255, 210, 63), (255, 243, 176), (123, 211, 137)
SS = 4  # supersampling for smooth edges
ROOT = Path(__file__).resolve().parents[2]
MOBILE = ROOT / "mobile"


def bezier(p0, p1, p2, p3, n=24):
    return [tuple((1 - t) ** 3 * a + 3 * (1 - t) ** 2 * t * b + 3 * (1 - t) * t ** 2 * c + t ** 3 * d
                  for a, b, c, d in zip(p0, p1, p2, p3)) for t in (i / n for i in range(n + 1))]


def draw_mark(d, s, ox, oy):
    """The slice and leaf, in SVG units scaled by s and shifted by (ox, oy)."""
    P = lambda x, y: (ox + x * s, oy + y * s)
    def circle(cx, cy, r, fill):
        (x, y) = P(cx, cy)
        d.ellipse([x - r * s, y - r * s, x + r * s, y + r * s], fill=fill)
    circle(32, 33, 20, LIME)
    circle(32, 33, 16.5, PULP)
    w = 2.4 * s
    for x2, y2 in [(32, 18), (45, 25.5), (45, 40.5), (32, 48), (19, 40.5), (19, 25.5)]:
        d.line([P(32, 33), P(x2, y2)], fill=LIME, width=round(w))
        circle(x2, y2, 1.2, LIME)  # round cap
    circle(32, 33, 2.6, LIME)
    leaf = bezier((42, 9), (48, 9), (52, 12), (53, 17)) + bezier((53, 17), (48, 18), (43, 16), (41, 12))
    d.polygon([P(x, y) for x, y in leaf], fill=LEAF)


def render(size, *, rounded=True, background=True, scale=1.0):
    """scale < 1 shrinks the mark inside the canvas (for adaptive/maskable safe zones)."""
    big = size * SS
    img = Image.new("RGBA", (big, big), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    if background:
        if rounded:
            d.rounded_rectangle([0, 0, big - 1, big - 1], radius=big * 16 / 64, fill=GREEN)
        else:
            d.rectangle([0, 0, big, big], fill=GREEN)
    s = big / 64 * scale
    off = (big - 64 * s) / 2
    draw_mark(d, s, off, off)
    return img.resize((size, size), Image.LANCZOS)


def save(img, path, opaque=False):
    path.parent.mkdir(parents=True, exist_ok=True)
    (img.convert("RGB") if opaque else img).save(path)
    print("wrote", path.relative_to(ROOT))


# Android: legacy icons (older launchers) + adaptive icon (Android 8+): green background, mark kept
# inside the 66/108 safe circle so every launcher mask shows all of it.
res = MOBILE / "android/app/src/main/res"
for name, px in {"mdpi": 48, "hdpi": 72, "xhdpi": 96, "xxhdpi": 144, "xxxhdpi": 192}.items():
    save(render(px), res / f"mipmap-{name}/ic_launcher.png")
    save(render(px * 108 // 48, background=False, scale=0.62), res / f"mipmap-{name}/ic_launcher_foreground.png")
(res / "mipmap-anydpi-v26").mkdir(exist_ok=True)
(res / "mipmap-anydpi-v26/ic_launcher.xml").write_text(
    '<?xml version="1.0" encoding="utf-8"?>\n'
    '<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">\n'
    '    <background android:drawable="@color/ic_launcher_background"/>\n'
    '    <foreground android:drawable="@mipmap/ic_launcher_foreground"/>\n'
    '</adaptive-icon>\n')
(res / "values/ic_launcher_background.xml").write_text(
    '<?xml version="1.0" encoding="utf-8"?>\n<resources>\n'
    '    <color name="ic_launcher_background">#0B6B3A</color>\n</resources>\n')

# iOS: square, opaque (iOS applies its own rounded mask).
ios = MOBILE / "ios/Runner/Assets.xcassets/AppIcon.appiconset"
for f in ios.glob("Icon-App-*.png"):
    pt, mult = f.stem.removeprefix("Icon-App-").split("@")
    px = round(float(pt.split("x")[0]) * int(mult.rstrip("x")))
    save(render(px, rounded=False), f, opaque=True)

# Web (PWA): normal icons keep the rounded tile; maskable ones are full-bleed with a safe zone.
web = MOBILE / "web"
save(render(32), web / "favicon.png")
for px in (192, 512):
    save(render(px), web / f"icons/Icon-{px}.png")
    save(render(px, rounded=False, scale=0.8), web / f"icons/Icon-maskable-{px}.png")

# Windows desktop build.
ico = MOBILE / "windows/runner/resources/app_icon.ico"
render(256).save(ico, sizes=[(16, 16), (24, 24), (32, 32), (48, 48), (64, 64), (128, 128), (256, 256)])
print("wrote", ico.relative_to(ROOT))

# A large PNG for stores and docs.
save(render(1024), ROOT / "branding/ojas-icon-1024.png")
