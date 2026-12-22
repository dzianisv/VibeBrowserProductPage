#!/usr/bin/env python3
"""Studio-frame assets for demo videos (used by scripts/demo-video.sh frame).

Writes a 1920x1080 (or --canvas) backdrop PNG with a soft gradient, ambient
brand-colour blobs, a soft drop shadow and a subtle 1 px border around the
video slot, plus a grayscale rounded-corner alpha mask the size of the slot.
Prints "X Y VW VH": where the scaled video goes on the canvas.
"""
import argparse
from PIL import Image, ImageDraw, ImageFilter

ap = argparse.ArgumentParser()
ap.add_argument("vw", type=int, help="source video width")
ap.add_argument("vh", type=int, help="source video height")
ap.add_argument("bg", help="output backdrop PNG")
ap.add_argument("mask", help="output alpha mask PNG")
ap.add_argument("--canvas", default="1920x1080")
ap.add_argument("--pad", type=int, default=56, help="minimum padding around the video")
ap.add_argument("--radius", type=int, default=22, help="corner radius in px")
ap.add_argument("--theme", choices=["light", "dark"], default="light")
a = ap.parse_args()

CW, CH = map(int, a.canvas.split("x"))
SS = 4  # supersampling keeps the rounded corners smooth

# Fit the video inside the padded canvas, keep aspect ratio, even dimensions.
tw = CW - 2 * a.pad
th = tw * a.vh / a.vw
if th > CH - 2 * a.pad:
    th = CH - 2 * a.pad
    tw = th * a.vw / a.vh
VW = int(tw) // 2 * 2
VH = int(round(VW * a.vh / a.vw)) // 2 * 2
X = (CW - VW) // 2
Y = (CH - VH) // 2


def hexc(h):
    h = h.lstrip("#")
    return tuple(int(h[i:i + 2], 16) for i in (0, 2, 4))


def lerp(c1, c2, t):
    return tuple(int(round(c1[i] + (c2[i] - c1[i]) * t)) for i in range(3))


if a.theme == "light":
    # lavender -> near white -> blush, matching the purple/pink vibebrowser.app palette
    c_tl, c_mid, c_br = hexc("#e9e3fb"), hexc("#f6f4fc"), hexc("#fbe6f1")
    blobs = [
        (0.08, 0.10, 0.55, 0.75, "#c4b5fd", 120),
        (0.95, 0.92, 0.55, 0.75, "#f9a8d4", 110),
        (0.90, 0.05, 0.40, 0.55, "#bfdbfe", 70),
        (0.05, 0.95, 0.40, 0.55, "#ddd6fe", 80),
    ]
    shadow_rgb, shadow_a, shadow_blur, shadow_dy = (49, 30, 92), 95, 34, 18
    border = (255, 255, 255, 170)
else:
    c_tl, c_mid, c_br = hexc("#0f172a"), hexc("#1e1b4b"), hexc("#111827")
    blobs = [
        (0.10, 0.10, 0.55, 0.75, "#6d28d9", 110),
        (0.95, 0.92, 0.55, 0.75, "#be185d", 90),
        (0.90, 0.05, 0.40, 0.55, "#4338ca", 80),
    ]
    shadow_rgb, shadow_a, shadow_blur, shadow_dy = (0, 0, 0), 150, 36, 18
    border = (255, 255, 255, 60)

g = Image.new("RGB", (64, 36))
px = g.load()
for y in range(36):
    for x in range(64):
        t = (x / 63 + y / 35) / 2
        px[x, y] = lerp(c_tl, c_mid, t * 2) if t < 0.5 else lerp(c_mid, c_br, (t - 0.5) * 2)
bg = g.resize((CW, CH), Image.BICUBIC).convert("RGBA")

for cx, cy, rx, ry, col, alpha in blobs:
    layer = Image.new("RGBA", (CW // 4, CH // 4), (0, 0, 0, 0))
    bx, by, brx, bry = cx * CW / 4, cy * CH / 4, rx * CW / 4, ry * CH / 4
    ImageDraw.Draw(layer).ellipse([bx - brx, by - bry, bx + brx, by + bry], fill=hexc(col) + (alpha,))
    layer = layer.filter(ImageFilter.GaussianBlur(40)).resize((CW, CH), Image.BICUBIC)
    bg = Image.alpha_composite(bg, layer)


def rrect_mask(size, box, radius):
    m = Image.new("L", (size[0] * SS, size[1] * SS), 0)
    ImageDraw.Draw(m).rounded_rectangle([b * SS for b in box], radius=radius * SS, fill=255)
    return m.resize(size, Image.LANCZOS)


def add_shadow(base, box, alpha, blur):
    sh = Image.new("RGBA", (CW, CH), shadow_rgb + (0,))
    m = rrect_mask((CW, CH), box, a.radius).point(lambda v: v * alpha // 255)
    sh.putalpha(m.filter(ImageFilter.GaussianBlur(blur)))
    return Image.alpha_composite(base, sh)


bg = add_shadow(bg, (X, Y + shadow_dy, X + VW, Y + VH + shadow_dy), shadow_a, shadow_blur)
bg = add_shadow(bg, (X, Y + 4, X + VW, Y + VH + 4), shadow_a // 2, 8)

rrect_mask((VW, VH), (0, 0, VW, VH), a.radius).save(a.mask)

bl = Image.new("RGBA", (CW * SS, CH * SS), (0, 0, 0, 0))
ImageDraw.Draw(bl).rounded_rectangle(
    [(X - 1) * SS, (Y - 1) * SS, (X + VW + 1) * SS, (Y + VH + 1) * SS],
    radius=(a.radius + 1) * SS, outline=border, width=SS)
bg = Image.alpha_composite(bg, bl.resize((CW, CH), Image.LANCZOS))
bg.convert("RGB").save(a.bg, optimize=True)
print(X, Y, VW, VH)
