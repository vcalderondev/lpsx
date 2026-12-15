#!/bin/sh
# Build LPSX for the PlayStation Classic inside the PSC toolchain container:
#   ./toolchain/psc lpsx/build.sh      -> lpsx/out/lpsx (+ psc-check report)
set -e
. /opt/psc/bin/psc-env
cd "$(dirname "$0")"
mkdir -p out
rm -f out/lpsx
$CC $PSC_FLAGS -O2 -std=gnu11 -Wall -Wno-unused-function -Wno-format-truncation \
   -Ithird_party/include -Ithird_party -I/opt/psc/sysroot/usr/include/SDL2 -D_REENTRANT -DLPSX_ALSA \
   src/main.c src/i18n.c src/settings.c src/panel.c src/profiles.c src/launch.c src/attract.c \
   src/music.c src/status.c src/stats.c src/welcome.c src/collections.c src/gamemenu.c src/details.c src/theme.c src/render.c src/playdialog.c src/crt.c src/filepicker.c src/transfer.c src/audit.c src/net.c src/conn.c src/kern.c src/image.c src/ui.c src/update.c src/padwait.c src/module.c src/mod_net.c src/inifile.c -o out/lpsx \
   -lSDL2 -lSDL2_image -lSDL2_ttf -lGLESv2 -lasound -lz -lm -lpthread 2>&1 | grep -v "dynsym local symbol" || true
[ -f out/lpsx ] || { echo "build failed"; exit 1; }
$STRIP out/lpsx
rm -f out/lpsx-buttons
$CC $PSC_FLAGS -O2 -std=gnu11 -Wall -Wno-format-truncation src/buttons.c src/inifile.c -o out/lpsx-buttons -lm
$STRIP out/lpsx-buttons
ls -la out/lpsx out/lpsx-buttons
psc-check out/lpsx out/lpsx-buttons
# Keep the README's binary size current: the text between <!-- lpsx-size --> and
# <!-- /lpsx-size --> becomes the stripped size of out/lpsx, rounded to KB.
kb=$(( ($(wc -c < out/lpsx) + 512) / 1024 ))
if grep -q '<!-- lpsx-size -->' README.md 2>/dev/null; then
   sed "s|<!-- lpsx-size -->[^<]*<!-- /lpsx-size -->|<!-- lpsx-size -->~$kb KB<!-- /lpsx-size -->|" \
      README.md > out/README.md.tmp
   # rewrite in place (keeps the file's owner and mode) and only when the size changed
   cmp -s out/README.md.tmp README.md || cat out/README.md.tmp > README.md
   rm -f out/README.md.tmp
   echo "README: lpsx binary ~$kb KB"
fi
