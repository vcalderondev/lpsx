#!/bin/sh
# Install LPSX onto the console's USB stick as /lpsx (MD5-verified, no ._ files, ejects).
#   tools/install.sh [--cores DIR]          binaries + run.sh/boot.sh + data + system declarations
#                                           + assets + lpsx-play and its engines (+ libretro cores from DIR)
#   tools/install.sh --bg <system>/<game dir> <img>  per-game background -> /games/<system>/<dir>/background.<ext>
# USB mount point: $LPSX_USB (default /Volumes/SONY); LPSX_NO_EJECT=1 leaves it mounted
set -e
cd "$(dirname "$0")/.."
VOL="${LPSX_USB:-/Volumes/SONY}"
[ -d "$VOL" ] || { echo "USB not mounted at $VOL"; exit 1; }

copy_file() {  # src dst
  mkdir -p "$(dirname "$2")"
  COPYFILE_DISABLE=1 cp -X "$1" "$2"
  [ "$(md5 -q "$1")" = "$(md5 -q "$2")" ] || { echo "MD5 mismatch: $2"; exit 1; }
  echo "ok  $2"
}

if [ "$1" = "--bg" ]; then
  copy_file "$3" "$VOL/games/$2/background.${3##*.}"
  find "$VOL/games/$2" -name '._*' -type f -delete
else
  [ -f out/lpsx ] || { echo "build first: out/lpsx missing"; exit 1; }
  copy_file out/lpsx "$VOL/lpsx/lpsx"
  [ -f out/lpsx-buttons ] && copy_file out/lpsx-buttons "$VOL/lpsx/lpsx-buttons"
  copy_file scripts/run.sh "$VOL/lpsx/run.sh"
  copy_file scripts/boot.sh "$VOL/lpsx/boot.sh"
  copy_file scripts/update.sh "$VOL/lpsx/update.sh"
  for f in dist/*; do [ -f "$f" ] || continue; copy_file "$f" "$VOL/lpsx/$(basename "$f")"; done
  for f in dist/lang/*.lang; do copy_file "$f" "$VOL/lpsx/lang/$(basename "$f")"; done
  for f in dist/shaders/*; do [ -f "$f" ] || continue; copy_file "$f" "$VOL/lpsx/shaders/$(basename "$f")"; done
  for f in dist/systems/*; do [ -f "$f" ] || continue; copy_file "$f" "$VOL/lpsx/systems/$(basename "$f")"; done
  for f in dist/themes/*/* dist/themes/*/*/*; do [ -f "$f" ] || continue; t=${f#dist/themes/}; mkdir -p "$VOL/lpsx/themes/${t%/*}"; copy_file "$f" "$VOL/lpsx/themes/$t"; done
  copy_file assets/splash.png "$VOL/lpsx/assets/splash.png"
  copy_file assets/splash-1080.png "$VOL/lpsx/assets/splash-1080.png"
  for f in assets/boot/*.png; do copy_file "$f" "$VOL/lpsx/assets/boot/$(basename "$f")"; done
  for d in glyphs fonts; do
    for f in assets/$d/*; do [ -f "$f" ] || continue; copy_file "$f" "$VOL/lpsx/assets/$d/$(basename "$f")"; done
  done
  for f in assets/launch/*/*; do [ -f "$f" ] || continue; t=${f#assets/launch/}; mkdir -p "$VOL/lpsx/assets/launch/${t%/*}"; copy_file "$f" "$VOL/lpsx/assets/launch/$t"; done
  for f in assets/brand/*.png; do copy_file "$f" "$VOL/lpsx/assets/brand/$(basename "$f")"; done
  for f in assets/ui/*.png; do copy_file "$f" "$VOL/lpsx/assets/ui/$(basename "$f")"; done
  mkdir -p "$VOL/lpsx/profiles"
  # native systems (runner = native): lpsx-play and the engines, built in their own
  # repositories (LPSX_PLAY_BIN, LPSX_ENGINES: a folder of lpsx-*.so)
  LP_BIN="${LPSX_PLAY_BIN:-../lpsx-play/out/psc/lpsx-play}"
  [ -f "$LP_BIN" ] && copy_file "$LP_BIN" "$VOL/lpsx/lpsx-play" || echo "warning: no $LP_BIN, native systems will not start"
  for f in ${LPSX_ENGINES:-../../emulation/lpsx-*/out/psc}/lpsx-*.so; do
    [ -f "$f" ] && copy_file "$f" "$VOL/lpsx/engines/$(basename "$f")"
  done
  if [ "$1" = "--cores" ] && [ -d "$2" ]; then
    for f in "$2"/*.so; do copy_file "$f" "$VOL/lpsx/cores/$(basename "$f")"; done
  fi
  find "$VOL/lpsx" -name '._*' -type f -delete
  [ -e "$VOL/._lpsx" ] && rm "$VOL/._lpsx"
fi
sync
[ -n "$LPSX_NO_EJECT" ] && exit 0   # something else is still using the stick
for i in 1 2 3 4 5; do diskutil eject "$VOL" && break; sleep 2; done
