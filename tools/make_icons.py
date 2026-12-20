#!/usr/bin/env python3
"""Draws the app icons from code (Pillow): an impossible isometric stair block under
a gold sun, with NERA's hooded silhouette on top.

Outputs (assets/icons/):
  icon_192.png        legacy launcher icon (full bleed)
  icon_fg_432.png     adaptive-icon foreground (transparent, art inside the 66% safe zone)
  icon_bg_432.png     adaptive-icon background (gradient sky)
  icon_mono_432.png   themed-icon silhouette (Android 13+)
  icon_512.png        store / desktop size
and icon.svg at the project root (editor / desktop icon, same motif in vector form).

    python3 tools/make_icons.py
"""
import math
import os

from PIL import Image, ImageDraw, ImageFilter

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
OUT = os.path.join(ROOT, "assets", "icons")

MIDNIGHT = (14, 20, 48)
DEEP = (27, 22, 64)
LAVENDER = (106, 76, 140)
CORAL = (238, 138, 106)
GOLD = (246, 205, 120)
IVORY = (244, 234, 214)
IVORY_SIDE = (214, 196, 168)
IVORY_DARK = (168, 148, 128)
TURQ = (88, 170, 168)
TURQ_DARK = (52, 112, 120)


def lerp(a, b, t):
    return tuple(int(a[i] + (b[i] - a[i]) * t) for i in range(len(a)))


def background(size: int) -> Image.Image:
    img = Image.new("RGB", (size, size))
    px = img.load()
    for y in range(size):
        t = y / (size - 1)
        if t < 0.55:
            c = lerp(MIDNIGHT, DEEP, t / 0.55)
        elif t < 0.85:
            c = lerp(DEEP, LAVENDER, (t - 0.55) / 0.3)
        else:
            c = lerp(LAVENDER, CORAL, (t - 0.85) / 0.15)
        for x in range(size):
            px[x, y] = c
    # soft gold halo behind the motif
    halo = Image.new("L", (size, size), 0)
    d = ImageDraw.Draw(halo)
    r = size * 0.34
    cx, cy = size * 0.5, size * 0.42
    d.ellipse([cx - r, cy - r, cx + r, cy + r], fill=110)
    halo = halo.filter(ImageFilter.GaussianBlur(size * 0.12))
    img = Image.composite(Image.new("RGB", (size, size), GOLD), img, halo)
    # a few stars
    d2 = ImageDraw.Draw(img)
    for i in range(18):
        sx = (math.sin(i * 12.9898) * 43758.5453) % 1.0
        sy = (math.sin(i * 78.233) * 12543.123) % 1.0 * 0.5
        rr = max(1, size // 260)
        d2.ellipse([sx * size - rr, sy * size - rr, sx * size + rr, sy * size + rr], fill=(230, 226, 240))
    return img


def iso(x, y, z, s, ox, oy):
    """Isometric projection of block coords (x right-back, z left-back, y up)."""
    return (ox + (x - z) * s * 0.866, oy + (x + z) * s * 0.5 - y * s)


def cube(d: ImageDraw.ImageDraw, x, y, z, s, ox, oy, top, left, right):
    p = lambda a, b, c: iso(a, b, c, s, ox, oy)
    edge = max(1, int(s * 0.025))
    line = lambda c: tuple(int(v * 0.82) for v in c)
    d.polygon([p(x, y + 1, z), p(x + 1, y + 1, z), p(x + 1, y + 1, z + 1), p(x, y + 1, z + 1)], fill=top, outline=line(top), width=edge)
    d.polygon([p(x, y, z + 1), p(x + 1, y, z + 1), p(x + 1, y + 1, z + 1), p(x, y + 1, z + 1)], fill=left, outline=line(left), width=edge)
    d.polygon([p(x + 1, y, z), p(x + 1, y, z + 1), p(x + 1, y + 1, z + 1), p(x + 1, y + 1, z)], fill=right, outline=line(right), width=edge)


def motif(size: int, scale: float = 1.0) -> Image.Image:
    """Transparent layer: sun, impossible stair block, NERA."""
    ss = 4  # supersample
    S = size * ss
    img = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    s = S * 0.105 * scale
    ox, oy = S * 0.5, S * 0.5 + s * 0.2
    # sun / goal ring
    cx, cy, r = S * 0.5, S * 0.5 - s * 2.55, s * 0.95
    glow = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    gd = ImageDraw.Draw(glow)
    gd.ellipse([cx - r * 1.8, cy - r * 1.8, cx + r * 1.8, cy + r * 1.8], fill=GOLD + (120,))
    glow = glow.filter(ImageFilter.GaussianBlur(s * 0.6))
    img.alpha_composite(glow)
    d = ImageDraw.Draw(img)
    d.ellipse([cx - r, cy - r, cx + r, cy + r], outline=GOLD + (255,), width=int(s * 0.16))
    # impossible stair: an L of blocks whose far end climbs back onto its start
    blocks = [(-1, -1, 0), (0, -1, 0), (1, -1, 0), (1, -1, -1), (1, -1, -2), (1, 0, -2), (0, 0, -2), (-1, 1, -2)]
    blocks.sort(key=lambda b: (b[0] + b[2], b[1]))
    for (x, y, z) in blocks:
        top, left, right = IVORY, IVORY_SIDE, IVORY_DARK
        if (x, y, z) == (1, -1, -2) or (x, y, z) == (1, 0, -2):
            top, left, right = (180, 226, 220), TURQ, TURQ_DARK
        cube(d, x - 0.5, y - 1.2, z + 0.5, s, ox, oy, top, left, right)
    # NERA on the front block: cloak, hood, glowing eye
    bx, by = iso(-1.0, -1.2, 1.0, s, ox, oy)
    w, h = s * 0.62, s * 1.15
    d.polygon([(bx - w * 0.5, by), (bx + w * 0.5, by), (bx + w * 0.16, by - h * 0.72), (bx - w * 0.16, by - h * 0.72)], fill=CORAL + (255,))
    hr = w * 0.36
    hx, hy = bx, by - h * 0.78
    d.ellipse([hx - hr, hy - hr, hx + hr, hy + hr], fill=CORAL + (255,))
    d.polygon([(hx - hr * 0.6, hy - hr * 0.6), (hx, hy - hr * 1.9), (hx + hr * 0.5, hy - hr * 0.7)], fill=CORAL + (255,))
    fr = hr * 0.62
    d.ellipse([hx - fr, hy - fr * 0.7, hx + fr, hy + fr * 0.9], fill=(40, 30, 60, 255))
    er = hr * 0.2
    d.ellipse([hx - er, hy - er * 0.4, hx + er, hy + er * 1.6], fill=GOLD + (255,))
    # recentre the whole motif (sun included) in the canvas
    bbox = img.getchannel("A").point(lambda a: 255 if a > 40 else 0).getbbox()
    if bbox:
        art = img.crop(bbox)
        img = Image.new("RGBA", (S, S), (0, 0, 0, 0))
        img.alpha_composite(art, ((S - art.width) // 2, (S - art.height) // 2))
    return img.resize((size, size), Image.LANCZOS)


def main() -> None:
    os.makedirs(OUT, exist_ok=True)
    bg432 = background(432)
    bg432.save(os.path.join(OUT, "icon_bg_432.png"))
    # adaptive foreground: art must sit within the central 66% (safe zone)
    fg = motif(432, scale=0.66)
    fg.save(os.path.join(OUT, "icon_fg_432.png"))
    # themed (monochrome) icon for Android 13+: the launcher tints this silhouette
    mono = Image.new("RGBA", fg.size, (255, 255, 255, 0))
    mono.putalpha(fg.getchannel("A"))
    mono.save(os.path.join(OUT, "icon_mono_432.png"))
    for size in (192, 512):
        full = background(size).convert("RGBA")
        full.alpha_composite(motif(size, scale=0.92))
        full.convert("RGB").save(os.path.join(OUT, "icon_%d.png" % size))
    # editor/desktop icon: embed the 256 px render in an SVG wrapper
    import base64
    import io
    buf = io.BytesIO()
    full = background(256).convert("RGBA")
    full.alpha_composite(motif(256, scale=0.92))
    full.convert("RGB").save(buf, "PNG")
    b64 = base64.b64encode(buf.getvalue()).decode()
    with open(os.path.join(ROOT, "icon.svg"), "w") as f:
        f.write('<svg xmlns="http://www.w3.org/2000/svg" xmlns:xlink="http://www.w3.org/1999/xlink" '
                'width="256" height="256" viewBox="0 0 256 256">'
                '<image width="256" height="256" xlink:href="data:image/png;base64,%s"/></svg>\n' % b64)
    print("icons written to", os.path.relpath(OUT, ROOT))


if __name__ == "__main__":
    main()
