#!/usr/bin/env python3
"""Generate the art of Lumen's RetroArch menu: Ozone's "Lumen PSX" colour theme
(psc-platform retroarch/patches/0005) reads it from <assets>/ozone/png/.

Shapes only, in the lumen-design tokens: the focused row is a quiet white fill (glass
selected, white 16 %) inside a 3 px white focus ring; the switch is Lumen's ui_switch
(a pill track and a light knob); a chosen item is an accent dot (ui_mark).

  ozone/png/cursor_border.png        the focus ring, 80x80 9-slice (white, Ozone tints it)
  ozone/png/lumen/cursor_noborder.png the focused row's fill, 80x80 9-slice
  ozone/png/lumen/cursor_static.png  fill + ring in one (the on-screen keyboard's cursor)
  ozone/png/lumen/switch.png         the switch track: a white pill, 46x26 at 2x
  ozone/png/lumen/switch_knob.png    the switch knob: a white disc, 20 px at 2x
  ozone/png/lumen/check.png          the chosen item: an accent dot, 30 px box at 2x

Ozone draws the cursor slices with a 20 px corner (scaled with the menu), so the ring's
corner radius stays inside it. Drawn at 8x and downsampled (smooth edges).

Usage: python3 tools/make-ra-theme.py [out_dir]   (default: assets/retroarch)
Requires Pillow.
"""
import os
import sys

from PIL import Image, ImageDraw

SS = 8                               # supersampling
WHITE = (255, 255, 255)
ACCENT = (0x5C, 0x99, 0xFF)          # TC_ACCENT of src/theme.c (0.36, 0.60, 1.00)
FILL_A = round(0.16 * 255)           # glass.selected: theme value "selected" (0.16)

# 9-slice geometry (texture px = menu px at scale 1): ring 3 px, 3 px away from the fill
SLICE = 80
RING_IN = 4                          # outer edge of the ring
RING_W = 3
RING_R = 16                          # its outer corner radius
GAP = 3
FILL_IN = RING_IN + RING_W + GAP     # 10
FILL_R = RING_R - RING_W - GAP       # 10


def canvas(w, h):
    return Image.new("RGBA", (w * SS, h * SS), (0, 0, 0, 0))


def done(im, w, h):
    return im.resize((w, h), Image.LANCZOS)


def rrect(d, inset, r, size, fill):
    a = inset * SS
    b = (size - inset) * SS - 1
    d.rounded_rectangle((a, a, b, b), radius=r * SS, fill=fill)


def ring():
    im = canvas(SLICE, SLICE)
    d = ImageDraw.Draw(im)
    rrect(d, RING_IN, RING_R, SLICE, WHITE + (255,))
    rrect(d, RING_IN + RING_W, RING_R - RING_W, SLICE, (0, 0, 0, 0))
    return done(im, SLICE, SLICE)


def fill():
    im = canvas(SLICE, SLICE)
    rrect(ImageDraw.Draw(im), FILL_IN, FILL_R, SLICE, WHITE + (FILL_A,))
    return done(im, SLICE, SLICE)


def pill(w, h):
    im = canvas(w, h)
    ImageDraw.Draw(im).rounded_rectangle((0, 0, w * SS - 1, h * SS - 1), radius=h * SS // 2, fill=WHITE + (255,))
    return done(im, w, h)


def disc(box, dia, rgb):
    im = canvas(box, box)
    o = (box - dia) * SS / 2
    ImageDraw.Draw(im).ellipse((o, o, o + dia * SS - 1, o + dia * SS - 1), fill=rgb + (255,))
    return done(im, box, box)


def main():
    out = sys.argv[1] if len(sys.argv) > 1 else os.path.join(os.path.dirname(__file__), "..", "assets", "retroarch")
    png = os.path.join(out, "ozone", "png")
    lumen = os.path.join(png, "lumen")
    os.makedirs(lumen, exist_ok=True)
    r, f = ring(), fill()
    r.save(os.path.join(png, "cursor_border.png"))
    f.save(os.path.join(lumen, "cursor_noborder.png"))
    Image.alpha_composite(f, r).save(os.path.join(lumen, "cursor_static.png"))
    pill(92, 52).save(os.path.join(lumen, "switch.png"))
    disc(40, 40, WHITE).save(os.path.join(lumen, "switch_knob.png"))
    disc(60, 22, ACCENT).save(os.path.join(lumen, "check.png"))
    print("wrote", os.path.normpath(png))


if __name__ == "__main__":
    main()
