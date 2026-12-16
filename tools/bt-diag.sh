#!/bin/sh
# Bluetooth audio diagnostics for LPSX, run on the console (over the USB serial
# console or directly: sh /media/lpsx/debug/bt-diag.sh). By default it
# gathers the state of the bluez-alsa A2DP chain and writes the full report to
# <home>/logs/bt-diag.log, echoing a one-line summary to stdout.
#
#   sh /media/lpsx/debug/bt-diag.sh            # passive report
#   sh /media/lpsx/debug/bt-diag.sh play <mac> # also play ~0.4 s of noise to <mac>
LPSX_HOME="${LPSX_HOME:-/media/lpsx}"
OUT="${LPSX_HOME}/logs/bt-diag.log"
BT=/tmp/lpsx-bt
ALSA_CONF="/usr/share/alsa/alsa.conf:${BT}/asound-bluealsa.conf"
mkdir -p "${LPSX_HOME}/logs" && : > "$OUT" || exit 1

say() { echo "$*" >> "$OUT"; }
hdr() { echo "" >> "$OUT"; echo "### $*" >> "$OUT"; }

say "=== LPSX Bluetooth audio diagnostics ==="
say "date: $(date)  uptime: $(cat /proc/uptime 2>/dev/null)"
say "uname: $(uname -a 2>/dev/null)"

hdr "processes"
say "bluetoothd: $(pidof bluetoothd 2>/dev/null || echo NOT-RUNNING)"
say "bluealsad:   $(pidof bluealsad 2>/dev/null || echo NOT-RUNNING)"
ps 2>/dev/null | grep -iE 'bluetoothd|bluealsa' | grep -v grep >> "$OUT"

hdr "kernel bluetooth"
say "hci devices: [$(ls /sys/class/bluetooth/ 2>/dev/null | tr '\n' ' ')]"
dmesg 2>/dev/null | grep -iE 'hci0|bluetooth|rtl|btrtl|firmware' | tail -n 30 >> "$OUT"

hdr "D-Bus names (blue)"
dbus-send --system --print-reply --dest=org.freedesktop.DBus /org/freedesktop/DBus \
  org.freedesktop.DBus.ListNames 2>&1 | grep -iE 'org\.blue|org\.freedesktop' >> "$OUT"

hdr "bluealsa manager + PCMs (the A2DP transports)"
dbus-send --system --print-reply --dest=org.bluealsa /org/bluealsa \
  org.freedesktop.DBus.Properties.Get string:org.bluealsa.Manager1 string:Version >> "$OUT" 2>&1
dbus-send --system --print-reply --dest=org.bluealsa /org/bluealsa \
  org.freedesktop.DBus.ObjectManager.GetManagedObjects >> "$OUT" 2>&1

hdr "bluealsa PCM objects (state/codec per transport)"
for p in $(dbus-send --system --print-reply --dest=org.bluealsa /org/bluealsa org.freedesktop.DBus.ObjectManager.GetManagedObjects 2>/dev/null | sed -n 's/.*object path "\(/org/bluealsa/[^"]*/a2dpsrc/sink\)".*/\1/p'); do
  say "--- PCM $p ---"
  for prop in Device Codec Mode Running Transport; do
    dbus-send --system --print-reply --dest=org.bluealsa "$p" \
      org.freedesktop.DBus.Properties.Get string:org.bluealsa.PCM1 string:$prop 2>&1 | sed 's/^/    /' >> "$OUT"
  done
done

hdr "devices (net.sh bt devices: mac paired connected name icon)"
sh "${LPSX_HOME}/net.sh" bt devices >> "$OUT" 2>&1

hdr "bluetoothctl info per device"
for mac in $(sh "${LPSX_HOME}/net.sh" bt devices 2>/dev/null | awk '{print $1}'); do
  say "--- $mac ---"
  LD_LIBRARY_PATH="${BT}/lib" "${BT}/bin/bluetoothctl" info "$mac" >> "$OUT" 2>&1
done

hdr "ALSA cards"
cat /proc/asound/cards >> "$OUT" 2>&1
aplay -l >> "$OUT" 2>&1

hdr "bluealsa ALSA config"
ls -la "${BT}/asound-bluealsa.conf" >> "$OUT" 2>&1
say "--- head of asound-bluealsa.conf ---"
head -n 20 "${BT}/asound-bluealsa.conf" >> "$OUT" 2>&1
say "--- 'bluealsa' in aplay -L (with ALSA_CONFIG_PATH) ---"
LD_LIBRARY_PATH="${BT}/lib" ALSA_CONFIG_PATH="$ALSA_CONF" aplay -L 2>&1 | grep -iA2 bluealsa >> "$OUT"

hdr "bluealsa per-device volume dir"
ls -la /run/lpsx-bt/lib/bluealsa >> "$OUT" 2>&1

hdr "logs tail"
say "--- bluealsad.log ---"; tail -n 60 "${LPSX_HOME}/logs/bluealsad.log" >> "$OUT" 2>&1
say "--- bluetoothd.log ---"; tail -n 60 "${LPSX_HOME}/logs/bluetoothd.log" >> "$OUT" 2>&1
say "--- net.log (bt/blue/audio lines) ---"
grep -iE 'bt |blue|a2dp|audio|pair|connect' "${LPSX_HOME}/logs/net.log" 2>/dev/null | tail -n 80 >> "$OUT"

if [ "$1" = "play" ] && [ -n "$2" ]; then
  mac="$2"
  hdr "A2DP playback test to $mac"
  # ~0.4 s of white noise through the bluealsa PCM: the headset must stream it.
  # LD_LIBRARY_PATH gives the plugin's transitive deps (GLib...); ALSA_CONFIG_PATH
  # teaches the console's alsa-lib 1.1.2 about the bluealsa PCM type.
  dd if=/dev/urandom bs=4096 count=16 2>/dev/null | \
    LD_LIBRARY_PATH="${BT}/lib" ALSA_CONFIG_PATH="$ALSA_CONF" \
    aplay -t raw -f S16_LE -c 2 -r 44100 -D "bluealsa:DEV=${mac},PROFILE=a2dp" - >> "$OUT" 2>&1
  say "aplay exit: $?"
fi

say "=== end ==="

# one-line summary for the serial console
up() { pidof "$1" >/dev/null 2>&1 && echo up || echo DOWN; }
pcms=$(dbus-send --system --print-reply --dest=org.bluealsa /org/bluealsa org.freedesktop.DBus.ObjectManager.GetManagedObjects 2>/dev/null | grep -c 'object path "/org/bluealsa/[^"]*/a2dpsrc/sink"')
echo "bt-diag: bluetoothd=$(up bluetoothd) bluealsad=$(up bluealsad) pcms=${pcms} -> ${OUT}"
