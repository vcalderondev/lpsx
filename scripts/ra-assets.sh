#!/bin/sh
# Lumen's look for RetroArch's menu: lay out the folder that retroarch.cfg names as
# assets_directory (/media/lumen/retroarch/assets on the console). RetroArch's Ozone menu
# driver, with its "Lumen PSX" colour theme (psc-platform retroarch/patches/0005), reads:
#
#   ozone/regular.ttf, ozone/bold.ttf   Outfit Regular and SemiBold (assets/fonts): the
#                                       menu and RetroArch's notifications
#   ozone/png/cursor_border.png         the focus ring    (tools/make-ra-theme.py, committed
#   ozone/png/lumen/*.png               cursor, switch,    in assets/retroarch/)
#                                       accent dot
#   xmb/monochrome/png/input_*.png      the PlayStation button glyphs (assets/glyphs): the
#                                       hints at the foot of the menu and the button rows of
#                                       the controls pages; Ozone looks for them there
#
# No other icon is shipped: Lumen's rows carry no decorative icons (lumen-design
# guidelines/04), and retroarch.cfg sets menu_ignore_missing_assets so Ozone draws the
# rest as text.
#
#   scripts/ra-assets.sh <out dir>     (run from anywhere; reads this repository)
set -e
HERE="$(cd "$(dirname "$0")/.." && pwd)"
OUT="$1"
[ -n "$OUT" ] || { echo "usage: $0 <out dir>" >&2; exit 2; }
A="$HERE/assets"
mkdir -p "$OUT/ozone/png" "$OUT/xmb/monochrome/png"
cp "$A/fonts/regular.ttf" "$OUT/ozone/regular.ttf"
if [ -f "$A/fonts/semibold.ttf" ]; then cp "$A/fonts/semibold.ttf" "$OUT/ozone/bold.ttf"
else cp "$A/fonts/bold.ttf" "$OUT/ozone/bold.ttf"; fi
cp -R "$A/retroarch/ozone/png/." "$OUT/ozone/png/"
# RetroArch's name for each button (the bottom face button is Cross, as on the pad)
for m in BTN-D:cross BTN-R:circle BTN-L:square BTN-U:triangle SELECT:select START:start \
         LB:l1 RB:r1 LT:l2 RT:r2; do
  cp "$A/glyphs/${m#*:}.png" "$OUT/xmb/monochrome/png/input_${m%%:*}.png"
done
