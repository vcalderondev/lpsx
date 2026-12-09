#!/bin/sh
# CPU cost on the console's Cortex-A35 of what the dashboard does when the selection moves
# and when it starts, estimated on the Mac: the console build of bench.c / sfx.c (the
# console's own SDL2_image, libpng, libjpeg, FreeType and libm, from device-dump) under
# QEMU's 32-bit ARM user mode, counting instructions. ms ~= M instructions x 0.80 (the
# calibration of lpsx-play's tools/a35-cost, README there).
#
#   tools/menu-cost/run.sh COVER.png BACKGROUND.jpg FONT.ttf
#
# Prints per operation: a cover's decode (the cover worker), a background's decode (the
# background worker), the title and a chip rasterised (main thread), and the interface
# sounds' synthesis (the audio thread the start-up waits for). The files must be inside
# the workspace's repos/ folder (the containers mount it). Needs the psc-toolchain image
# and lpsx-play's lpsx-a35-cost image (tools/a35-cost/cost.sh builds it).
set -e
HERE="$(cd "$(dirname "$0")" && pwd)"
LPSX="$(cd "$HERE/../.." && pwd)"
REPOS="$(cd "$LPSX" && while [ ! -d core/device-dump ] && [ "$PWD" != / ]; do cd ..; done; pwd)"
[ -d "$REPOS/core/device-dump" ] || { echo "no core/device-dump above $LPSX" >&2; exit 1; }
[ $# -eq 3 ] || { sed -n 2,15p "$0" >&2; exit 2; }
rel() { p="$(cd "$(dirname "$1")" && pwd)/$(basename "$1")"; case "$p" in "$REPOS"/*) echo "${p#$REPOS/}" ;; *) echo "not under $REPOS: $1" >&2; exit 2 ;; esac; }
COVER="$(rel "$1")"; BG="$(rel "$2")"; FONT="$(rel "$3")"; L="$(rel "$LPSX")"
mkdir -p "$LPSX/out/menu-cost"
docker run --rm -v "$REPOS":/work -v "$REPOS/core/device-dump/sysroot":/device:ro -w "/work/$L" psc-toolchain:gcc12-glibc2.24 sh -c '
   . /opt/psc/bin/psc-env
   F="$PSC_FLAGS -O2 -std=gnu11 -w -Ithird_party/include -Ithird_party -I/opt/psc/sysroot/usr/include/SDL2 -D_REENTRANT -Isrc"
   $CC $F tools/menu-cost/bench.c -o out/menu-cost/bench -lSDL2 -lSDL2_image -lSDL2_ttf -lm
   $CC $F -DLPSX_ALSA tools/menu-cost/sfx.c -o out/menu-cost/sfx -lSDL2 -lasound -lm -lpthread' 2>&1 | grep -v dynsym || true
insns() { docker run --rm -v "$REPOS":/work -w /work lpsx-a35-cost qemu-arm -L core/device-dump/sysroot \
   -plugin /opt/qemu/plugins/libinsn.so -d plugin "$@" 2>&1 | sed -n 's/^total insns: //p'; }
# one operation: (count N - count 1) / (N - 1)
one() { n=$1; shift; a=$(insns "$L/out/menu-cost/bench" "$1" 1 "$2" ${3:+"$3"}); b=$(insns "$L/out/menu-cost/bench" "$1" "$n" "$2" ${3:+"$3"})
   awk -v a="$a" -v b="$b" -v n="$n" -v w="$4" 'BEGIN { m = (b - a) / (n - 1) / 1e6; printf "%-34s %7.2f M instructions  ~%6.1f ms\n", w, m, m * 0.8 }'; }
one 6 cover "$COVER" "" "cover (PNG decode, cover worker)"
one 4 bg "$BG" "" "background (JPEG + scrim, bg worker)"
one 6 hero "Pokémon Edición Esmeralda" "$FONT" "title at 1080p (main thread)"
one 6 chip "2 jugadores" "$FONT" "chip at 1080p (main thread)"
one 6 title "Pokémon Edición Esmeralda" "$FONT" "details: title (main thread)"
one 6 value "12 h 45 min" "$FONT" "details: a figure (main thread)"
one 4 para "Neon Drift is an arcade racer set in a city that never sleeps. Tear through rain-slick highways at midnight, chain drifts through glowing tunnels and outrun a rival crew across twelve circuits. Tune six cars, unlock a hidden night league and race a friend in..." "$FONT" "details: description (main thread)"
a=$(insns "$L/out/menu-cost/sfx" 0); b=$(insns "$L/out/menu-cost/sfx" 1)
awk -v a="$a" -v b="$b" 'BEGIN { m = (b - a) / 1e6; printf "%-34s %7.2f M instructions  ~%6.1f ms\n", "interface sounds (audio thread)", m, m * 0.8 }'
