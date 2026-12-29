#!/bin/sh
# LPSX boot entry for the PlayStation Classic.
#
# Called once at power-on, after the USB stick (label SONY) is mounted on /media
# and the console's own UI has been stopped. It must never simply return: the
# caller reboots the console when this script ends.
#
#  1. stop the Sony UI processes and make sure Weston (Wayland) is running
#  2. run a LPSX session (frontend <-> RetroArch loop, see run.sh)
#  3. when the session ends (Select+Start) or LPSX fails, hand the console to
#     the stock Sony menu so it always stays usable; the power button works there.
LPSX_HOME="/media/lpsx"
# HOME FOLDER. It was lumen/ before the rename to LPSX. psc-platform's boot payload moves it
# before this script runs; this covers a console started through psc/execute. A rename on
# the same volume, or, beside an lpsx/ that is already there, a merge: what lpsx/ lacks
# moves in (settings, profiles, saves, backups), lpsx/'s own files win, and the old folder
# goes only when every move worked. The installed MANIFEST follows the new paths.
OLD_HOME=/media/lumen
merge_into() {  # src dst
  for e in "$1"/* "$1"/.[!.]*; do
    [ -e "$e" ] || continue
    t="$2/${e##*/}"
    if [ ! -e "$t" ]; then mv "$e" "$t" || merge_fail=1
    elif [ -d "$e" ] && [ -d "$t" ]; then merge_into "$e" "$t"
    fi
  done
}
if [ -d "${OLD_HOME}" ]; then
  if [ ! -e "${LPSX_HOME}" ]; then mv "${OLD_HOME}" "${LPSX_HOME}"
  else merge_fail=0; merge_into "${OLD_HOME}" "${LPSX_HOME}"; [ "${merge_fail}" = 0 ] && rm -rf "${OLD_HOME}"; fi
  [ -f "${LPSX_HOME}/MANIFEST" ] && sed -i 's#lumen/#lpsx/#g; s#^d lumen$#d lpsx#; s#^\# Lumen PSX #\# LPSX #' "${LPSX_HOME}/MANIFEST"
  case "$0" in "${OLD_HOME}"/*) [ -f "${LPSX_HOME}/boot.sh" ] && exec sh "${LPSX_HOME}/boot.sh" "$@" ;; esac
fi
LOG="${LPSX_HOME}/logs"
# POWER. Sony's power manager unmounts the stick before its suspend to RAM, and at the
# resume the kernel disconnects the stick and finds it again a few seconds later: whatever
# has to live through a suspend must not run from the stick or hold a file open on it
# (a shell reading its script from it, a binary paged in from it, an open log). So this
# script, run.sh, power.sh and lpsx-buttons run from copies in RAM (/tmp/lpsx-run) and
# log there; logsync.sh appends those logs to the stick. Verified on the console with a
# FAT32 stick (three suspend / resume cycles, 2026-11-15).
# <home>/debug/no-power-suspend turns it off: everything runs from the stick as before
# 0.14.1 and POWER is ignored.
RUN=/tmp/lpsx-run
if [ ! -f "${LPSX_HOME}/debug/no-power-suspend" ] && [ "${LPSX_RAM}" != 1 ]; then
  rm -rf "${RUN}"; mkdir -p "${RUN}"
  if cp "${LPSX_HOME}/boot.sh" "${LPSX_HOME}/run.sh" "${LPSX_HOME}/power.sh" "${LPSX_HOME}/lpsx-buttons" "${RUN}/" 2>/dev/null &&
     chmod 755 "${RUN}/lpsx-buttons"; then
    LPSX_RAM=1; export LPSX_RAM
    cd /
    exec sh "${RUN}/boot.sh" "$@"
  fi
  rm -rf "${RUN}"   # no room or no files: the usual way, POWER stays ignored
fi
mkdir -p "${LOG}"
: > /tmp/lpsx-usb-writers.pids   # processes that write to the stick (power.sh pauses them)
if [ "${LPSX_RAM}" = 1 ]; then
  SCRIPTS="${RUN}"; BUTTONS_LOG="${RUN}/buttons.log"
  exec >> "${RUN}/boot.log" 2>&1
  # RAM logs -> the stick every 2 s, one open-append-close per file. The offset of a log
  # only moves after its new part was appended, so a pass cut short (stick gone, this
  # process paused by power.sh) is simply taken again
  cat > "${RUN}/logsync.sh" <<'LOGSYNC'
#!/bin/sh
L=/media/lpsx/logs
while :; do
  for n in boot buttons suspend; do
    f=/tmp/lpsx-run/$n.log
    [ -f "$f" ] || continue
    off=$(cat "$f.off" 2>/dev/null || echo 0); size=$(wc -c < "$f")
    [ "$size" -gt "$off" ] || continue
    grep -q ' /media ' /proc/mounts || continue
    if tail -c +$((off + 1)) "$f" | head -c $((size - off)) >> "$L/$n.log" 2>/dev/null; then echo "$size" > "$f.off"; fi
  done
  [ "$1" = once ] && exit 0
  sleep 2
done
LOGSYNC
  sh "${RUN}/logsync.sh" &
  echo $! >> /tmp/lpsx-usb-writers.pids
else
  SCRIPTS="${LPSX_HOME}"; BUTTONS_LOG="${LOG}/buttons.log"
  exec >> "${LOG}/boot.log" 2>&1
fi
echo "=== lpsx boot $(date) ($(cut -d' ' -f1 /proc/uptime) s since power-on)"

echo "power: boot_id=$(cat /proc/sys/kernel/random/boot_id) resume_count=$(cat /data/power/resume_count 2>/dev/null)"

# The MT6397 RTC can be reset during cold boot. Keep the boot branch and
# wake source in the append-only log even when kernel.log is replaced.
dmesg | grep -E 'rtc_first_boot_init|\[RTC\] powerkey1|\[SPM\] wake up by|PM: suspend (entry|exit)|mt6397-rtc.*pdn1' | head -10
echo "power: rtc=$(cat /sys/class/rtc/rtc0/since_epoch 2>/dev/null) alarm=$(cat /sys/class/rtc/rtc0/wakealarm 2>/dev/null)"

# Reboot through systemd, the same path tools/psc-trial.sh uses on this console. The generic
# `reboot` command can hang here, and power_manage's safereboot handshake waits for Sony's
# frontend, which LPSX stops; that leaves the console green with a black screen. Stop the
# USB log writers and flush the RAM logs first; power_manage is only a last resort if
# systemctl itself fails.
reboot_log() {
  echo "reboot: $*"
  if [ "${LPSX_RAM}" = 1 ] && [ -f "${RUN}/logsync.sh" ]; then
    sh "${RUN}/logsync.sh" once 2>/dev/null
  fi
  sync
}

# The stock reboot unit runs after shutdown.target, umount.target and final.target.
# Keep the hook in RAM. It must work without /media and never block a reboot.
schedule_late_wake() {
  dir=/run/systemd/system/systemd-reboot.service.d
  conf="$dir/90-lpsx-wake.conf"
  mkdir -p "$dir" && (set -C
    printf "[Service]\nExecStartPre=-/bin/sh -c 'if ! read -r alarm < %s; then echo +%s > %s; fi'\n" "$wake" "$delay" "$wake" > "$conf"
  ) || return 1
  wake_hook="$conf"
  if systemctl daemon-reload &&
     systemctl --no-pager --full show -p ExecStartPre systemd-reboot.service | grep -Fq "echo +$delay > $wake"; then
    return 0
  fi
  remove_wake_hook
  return 1
}

remove_wake_hook() {
  [ -n "$wake_hook" ] || return 0
  rm -f "$wake_hook"
  wake_hook=""
  systemctl daemon-reload
}

# Sony's start_pman always enters standby at startup. Use the same one-shot
# RTC wake as its autostart path, without changing the internal filesystem.
# Relative times use the RTC itself, independent of NTP and the system clock.
arm_restart_wake() {
  rtc=/sys/class/rtc/rtc0
  wake="${rtc}/wakealarm"
  if [ ! -w "$wake" ] || ! existing=$(cat "$wake" 2>/dev/null); then
    reboot_log "RTC unavailable, press POWER if the console stays in standby"
    return
  fi
  if [ -n "$existing" ]; then
    reboot_log "keeping existing RTC alarm $existing"
    return
  fi
  delay=10
  if schedule_late_wake; then
    reboot_log "RTC wake scheduled at systemd-reboot.service (+$delay s, request rtc=$(cat "$rtc/since_epoch" 2>/dev/null))"
    return
  fi
  reboot_log "late RTC hook unavailable, arming before reboot"
  if ! printf '+%s\n' "$delay" > "$wake"; then
    reboot_log "RTC arm failed, press POWER if the console stays in standby"
    return
  fi
  armed=$(cat "$wake" 2>/dev/null)
  now=$(cat "${rtc}/since_epoch" 2>/dev/null)
  case "$armed" in
    ""|*[!0-9]*) armed=""; reboot_log "RTC write accepted, readback unavailable" ;;
    *) reboot_log "RTC wake armed at $armed (rtc=$now, requested +$delay s)" ;;
  esac
}

request_system_reboot() {
  # Keep command output in RAM so systemd can
  # unmount the stick even if a request blocks.
  wake_hook=""
  armed=""
  if [ "$1" = restart ]; then
    arm_restart_wake
  else
    reboot_log "power off, leaving Sony standby active"
  fi
  systemctl --no-block reboot > /tmp/lpsx-reboot.result 2>&1
  rc=$?
  if [ "$rc" = 0 ]; then
    reboot_log "systemd accepted request"
    return 0
  fi
  # Do not leave a timer behind after a rejected request or clear another alarm.
  remove_wake_hook
  if [ -n "$armed" ] && [ "$(cat "$wake" 2>/dev/null)" = "$armed" ]; then
    echo 0 > "$wake"
  fi
  reboot_log "systemctl returned $rc: $(head -c 256 /tmp/lpsx-reboot.result)"
  return 1
}

stop_reboot_worker() {
  case "$1" in ""|*[!0-9]*|0|1|$$) return ;; esac
  if kill "$1" 2>/dev/null; then stopping="$stopping $1"; fi
}

wait_reboot_workers() {
  polls=0
  while [ -n "$stopping" ]; do
    pending=""
    for pid in $stopping; do
      if kill -0 "$pid" 2>/dev/null; then pending="$pending $pid"; fi
    done
    [ -n "$pending" ] || return 0
    if [ "$polls" -ge 30 ]; then
      echo "reboot: worker timeout:$pending"
      return 0
    fi
    stopping="$pending"
    sleep 0.1
    polls=$((polls + 1))
  done
}

console_reboot() {
  cd /
  stopping=""
  stop_reboot_worker "${BUTTONS_PID:-}"
  # Weston keeps its log open on /media. An early update runs before the
  # compositor functions have been defined or any LPSX compositor started.
  stop_reboot_worker "${PW_SAMPLER:-}"
  if [ -n "${LPSX_WESTON:-}" ] && command -v pw_stop_weston >/dev/null; then
    pw_stop_weston
  fi
  for p in $(cat /tmp/lpsx-usb-writers.pids 2>/dev/null); do
    stop_reboot_worker "$p"
  done
  wait_reboot_workers
  reboot_log "requesting systemctl reboot"
  request_system_reboot "${1:-restart}" </dev/null &
  request_pid=$!
  if wait "$request_pid"; then
    # The reboot is queued; stay here while systemd shuts down.
    while :; do sleep 60; done
  fi
  reboot_log "power_manage fallback"
  while :; do
    if [ -w /data/power/control ]; then
      printf 'reboot' > /data/power/control 2>/dev/null
      sleep 5
    fi
    sleep 60
  done
}

# SOFTWARE UPDATE (src/update.c, update.sh). The installer runs from a RAM copy, never from
# the stick it rewrites. An install cut short by a power cut is finished here, before
# anything of LPSX starts, and the console restarts on the new files; when it cannot
# finish, the boot goes on with what is there (update.sh gives up after three tries).
update_install() {
  cp "${LPSX_HOME}/update.sh" /tmp/lpsx-update.sh 2>/dev/null || { echo "update: no update.sh"; return 1; }
  LPSX_HOME="${LPSX_HOME}" sh /tmp/lpsx-update.sh apply; r=$?
  rm -f /tmp/lpsx-update.sh; sync
  return $r
}
if [ -f "${LPSX_HOME}/.update/READY" ]; then
  echo "update: an install was left unfinished, finishing it"
  if update_install; then echo "update: done, restarting the console"; console_reboot; fi
fi

# CPU / GPU frequency policy, for the record (read only): governor, current and
# available frequencies of cpu0, and of every devfreq device (the GPU's, if any)
for f in scaling_governor scaling_cur_freq scaling_min_freq scaling_max_freq scaling_available_governors scaling_available_frequencies; do
  [ -r "/sys/devices/system/cpu/cpu0/cpufreq/$f" ] && echo "cpu0 $f: $(cat "/sys/devices/system/cpu/cpu0/cpufreq/$f" 2>/dev/null)"
done
for d in /sys/class/devfreq/*; do
  [ -d "$d" ] || continue
  for f in governor cur_freq min_freq max_freq available_governors available_frequencies; do
    [ -r "$d/$f" ] && echo "devfreq $(basename "$d") $f: $(cat "$d/$f" 2>/dev/null)"
  done
done
[ -d /sys/class/devfreq ] || echo "devfreq: none (no /sys/class/devfreq)"

export XDG_RUNTIME_DIR=/run/user/0
export HOME=/home/root
cd /home/root

# 1. take over the display
killall -s KILL showLogo sonyapp ui_menu auto_dimmer pcsx 2>/dev/null

# Boot splash. The boot payload shows it (a process named sdl_display) on Sony's Weston
# before this script runs: the logo with its letters dark, which is also the first frame
# of LPSX's own splash, and "Loading" in the language of settings.ini. It stays up for
# as long as its compositor lives, so the screen is black only while the compositor is
# swapped: splash_off right before a compositor stops, splash_on once the session's
# compositor is up (the payload leaves /tmp/lpsx-splash.sh to start it again; without
# it, an older payload, the screen stays black as before), and it goes for good when
# LPSX has drawn its own splash (below, before run.sh).
splash_off() { killall -s TERM sdl_display 2>/dev/null; }
splash_on() {  # display mode: 1080p picks the 1080p splash pictures, any other mode the 720p ones
  [ -f /tmp/lpsx-splash.sh ] || return 0
  pidof sdl_display >/dev/null 2>&1 && return 0
  sh /tmp/lpsx-splash.sh "$1" > /tmp/lpsx-splash.out 2>&1 &
}

# The console's HDMI driver exposes no EDID mode list. Give Weston an explicit
# modeline for every non-stock HDMI mode.
MODE_1080P="148.50 1920 2008 2052 2200 1080 1084 1089 1125 +hsync +vsync"
MODE_720P="74.25 1280 1390 1430 1650 720 725 730 750 +hsync +vsync"
MODE_1024X768="65.00 1024 1048 1184 1344 768 771 777 806 -hsync -vsync"
MODE_640X480="25.175 640 656 752 800 480 490 492 525 -hsync -vsync"
MODE_720X480="27.00 720 736 798 858 480 489 495 525 -hsync -vsync"
MODE_800X600="40.00 800 840 968 1056 600 601 605 628 +hsync +vsync"
MODE_1280X960="108.00 1280 1376 1488 1800 960 961 964 1000 +hsync +vsync"
disp_mode_line() {
  case "$1" in
    720p) echo "${MODE_720P}" ;;
    1080p) echo "${MODE_1080P}" ;;
    1024x768) echo "${MODE_1024X768}" ;;
    640x480) echo "${MODE_640X480}" ;;
    720x480) echo "${MODE_720X480}" ;;
    800x600) echo "${MODE_800X600}" ;;
    1280x960) echo "${MODE_1280X960}" ;;
    *) return 1 ;;
  esac
}
disp_mode_size() {
  case "$1" in 720p) echo 1280x720 ;; 1080p) echo 1920x1080 ;; *) echo "$1" ;; esac
}
display_config() {
  modeline=$(disp_mode_line "$1") || return 1
  sed "/^name=HDMI-A-1/{n;s/^mode=.*/mode=${modeline}/;}" /etc/xdg/weston/weston.ini > /tmp/lpsx-weston.ini || return 1
  # Weston 16 needs a forced connector because the HDMI driver supplies no EDID.
  # Stock Weston ignores these extra settings.
  sed -i -e '/^panel-location=none/a panel-position=none' \
         -e '/^name=HDMI-A-1/a force-on=true' \
         -e '/^\[core\]/a pageflip-timeout=1500' /tmp/lpsx-weston.ini
}
LPSX_WESTON=""
# Compositor: the PSC compositor built from source by psc-platform, psc-weston-16
# (Wayland 1.26 + Weston 16.0.2). Not a user choice; Sony's Weston 1.11 is only the
# fallback (RetroArch then runs with its KMS context, see lpsx.conf), or forced by hand
# with compositor=stock in settings.ini. The
# package is unpacked to RAM and overlaid on /usr (overlayfs: nothing on the eMMC
# changes, gone at power-off).
PW_VER=""; PW_ON=""; PW_SAMPLER=""
# Guard: <home>/compositor/.trying holds the version being tried and is removed once the
# frontend has presented frames. Still there at boot = that attempt never showed a
# picture (crash, black screen, power-off): a strike in .strikes-<version>; at the second
# in a row it becomes .failed-<version> and that version is skipped from then on (the
# installer clears it, or delete it by hand). A picture clears the strikes.
PW_MARK="${LPSX_HOME}/compositor/.trying"
# SDL3 (psc-platform's psc-sdl3.tar.gz: SDL3 + sdl2-compat, the SDL2 API on SDL3) goes in
# the same overlay as the compositor, so it only runs on Weston 16 (SDL3 needs
# xdg_wm_base; Sony's Weston 1.11 keeps SDL 2.0.4). Its own guard: .trying-sdl3 is set
# once Weston is up and cleared with the compositor's when LPSX has presented frames.
# Still there at boot = LPSX never showed a picture with SDL3: a strike, and at the
# second in a row .failed-sdl3, SDL 2.0.4 from then on; the compositor is not blamed. sdl=stock in settings.ini
# turns it off by hand.
SDL_PKG="${LPSX_HOME}/compositor/psc-sdl3.tar.gz"
SDL_MARK="${LPSX_HOME}/compositor/.trying-sdl3"
SDL_FAILED="${LPSX_HOME}/compositor/.failed-sdl3"
SDL_IN=""
pw_tar() {  # version -> package path
  [ -f "${LPSX_HOME}/compositor/psc-weston-$1.tar.gz" ] && echo "${LPSX_HOME}/compositor/psc-weston-$1.tar.gz"
}
# stop Weston politely first: Weston 16's libseat gives the VT back (text mode, keyboard)
# only when it exits normally; a SIGKILL leaves it in graphics mode
pw_stop_weston() {
  killall -s TERM weston 2>/dev/null
  i=0; while [ $i -lt 30 ] && pidof weston >/dev/null 2>&1; do sleep 0.1; i=$((i + 1)); done
  if pidof weston >/dev/null 2>&1; then
    killall -s KILL weston 2>/dev/null
    sleep 0.5
  fi
}
psc_weston_off() {
  [ -n "${PW_ON}" ] || return 0
  [ -n "${PW_SAMPLER}" ] && kill "${PW_SAMPLER}" 2>/dev/null
  pw_stop_weston
  if umount -l /usr; then rm -rf /tmp/pw_upper /tmp/pw_work; echo "psc compositor overlay removed"
  else echo "psc compositor: umount /usr failed"; fi
  export XDG_RUNTIME_DIR=/run/user/0
  PW_ON=""; LPSX_WESTON=""
  rm -f "${SDL_MARK}"; SDL_IN=""   # SDL3 lived in that overlay
}
weston_stock() {
  psc_weston_off
  [ -n "${LPSX_WESTON}" ] && { splash_off; killall -s KILL weston 2>/dev/null; sleep 1; LPSX_WESTON=""; }
  if ! systemctl status weston.service | grep -qE 'active\s+\(running\)'; then
    echo "starting weston (stock)"
    splash_off
    systemctl restart weston.service
  fi
}
weston_up() {  # seconds: wait for the Wayland socket
  i=0
  while [ $i -lt $(( $1 * 10 )) ]; do [ -S "${XDG_RUNTIME_DIR}/wayland-0" ] && return 0; sleep 0.1; i=$((i + 1)); done
  return 1
}
weston_custom() {  # log file, extra weston args...: start Weston with /tmp/lpsx-weston.ini
  wlog=$1; shift
  splash_off
  systemctl stop weston.service
  killall -s KILL weston 2>/dev/null
  rm -f "${XDG_RUNTIME_DIR}/wayland-0" "${XDG_RUNTIME_DIR}/wayland-0.lock"
  /usr/bin/weston-launch -u root -- --idle-time=4294967 --tty=1 --config=/tmp/lpsx-weston.ini "$@" \
    > "${wlog}" 2>&1 &
  LPSX_WESTON=$!
}
setting() { sed -n "s/^$1=//p" "${LPSX_HOME}/settings.ini" 2>/dev/null | tr -d '\r' | tail -1; }
DISPLAY_MODE=$(setting display)
COMPOSITOR=$(setting compositor)
[ -f /etc/xdg/weston/weston.ini ] || { DISPLAY_MODE=720p; COMPOSITOR=""; }
disp_mode_line "${DISPLAY_MODE}" >/dev/null || DISPLAY_MODE=720p
MODE_SIZE=$(disp_mode_size "${DISPLAY_MODE}")
display_config "${DISPLAY_MODE}"
STARTED=""
# start one PSC compositor version from its package; 0 = up with a mode set
try_psc_weston() {  # version package
  v=$1
  echo "compositor psc weston ${v} (${DISPLAY_MODE:-720p}): overlay from RAM"
  printf '%s\n' "${v}" > "${PW_MARK}"; sync
  # unpacked while Sony's Weston still shows the boot splash: the screen is black only
  # from here on, for the compositor swap itself
  echo "  $(date +%T) unpacking"
  mkdir -p /tmp/pw_upper/usr /tmp/pw_work/usr
  if ! tar xzpf "$2" -C /tmp/pw_upper/usr; then
    echo "psc compositor ${v}: unpack failed"; rm -rf /tmp/pw_upper /tmp/pw_work; return 1
  fi
  SDL_IN=""
  if [ -f "${SDL_PKG}" ] && [ "$(setting sdl)" != stock ] && [ ! -f "${SDL_FAILED}" ]; then
    if tar xzpf "${SDL_PKG}" -C /tmp/pw_upper/usr; then SDL_IN=1; echo "  $(date +%T) sdl3 + sdl2-compat in the overlay"
    else echo "sdl3: unpack failed, SDL 2.0.4"; rm -f /tmp/pw_upper/usr/lib/libSDL3* /tmp/pw_upper/usr/lib/libSDL2*; fi
  elif [ -f "${SDL_FAILED}" ]; then echo "sdl3: skipped (.failed-sdl3), SDL 2.0.4"
  fi
  echo "  $(date +%T) stopping Sony's weston"
  splash_off
  systemctl stop weston.service; pw_stop_weston
  echo "  $(date +%T) mounting overlay"
  if ! mount -t overlay overlay -o lowerdir=/usr,upperdir=/tmp/pw_upper/usr,workdir=/tmp/pw_work/usr /usr; then
    echo "psc compositor ${v}: overlay failed"; rm -rf /tmp/pw_upper /tmp/pw_work; return 1
  fi
  echo "  $(date +%T) starting weston ${v}"
  PW_ON=1
  # Sony's PAM session can remove /run/user/0 after weston-launch exits.
  # Keep the compositor socket and keyboard maps outside that session.
  export XDG_RUNTIME_DIR=/run/lpsx-wayland
  if ! (umask 077; mkdir -p "$XDG_RUNTIME_DIR" && chmod 0700 "$XDG_RUNTIME_DIR"); then
    psc_weston_off
    return 1
  fi
  # libseat's builtin backend takes the active VT (no --tty). Atomic KMS first
  # (psc-platform patch 0001), legacy KMS (no direct scanout) if it fails.
  chvt 1 2>/dev/null
  # scanout=0 in settings.ini (Settings > Display): everything through the GL renderer,
  # no client buffer straight on a KMS plane (default on: 1080p at ~59 fps)
  if [ "$(setting scanout)" = 0 ]; then export WESTON_FORCE_RENDERER=1; echo "weston: renderer only (scanout=0)"; else unset WESTON_FORCE_RENDERER; fi
  for kms in atomic legacy; do
    if [ "${kms}" = legacy ]; then export WESTON_DISABLE_ATOMIC=1; else unset WESTON_DISABLE_ATOMIC; fi
    psc_start_weston
    if psc_weston_ready; then echo "weston ${v}: ${kms} KMS"; break; fi
    echo "weston ${v} (${kms} KMS) did not come up: $(tail -4 "${LOG}/weston-psc.log" 2>/dev/null)"
    cp -f "${LOG}/weston-psc.log" "${LOG}/weston-psc-${kms}.log" 2>/dev/null
    pw_stop_weston; LPSX_WESTON=""
  done
  [ -n "${LPSX_WESTON}" ] || { psc_weston_off; return 1; }
  PW_VER=${v}
  [ -n "${SDL_IN}" ] && { : > "${SDL_MARK}"; sync; }
  echo "psc compositor up (${LPSX_WESTON}): $(/usr/bin/weston --version 2>&1 | head -1)"
  grep -aiE 'video modes|, current|scanout|atomic|renderer:|enabled with head' "${LOG}/weston-psc.log" | head -8
  # evidence: which plane each view lands on, sampled twice while the frontend runs
  ( sleep 14; [ -x /usr/bin/weston-debug ] || exit 0
    /usr/bin/weston-debug drm-backend > "${LOG}/weston-planes.log" 2>&1 & d=$!; sleep 2; kill $d 2>/dev/null
    sleep 20; [ -x /usr/bin/weston-debug ] || exit 0
    /usr/bin/weston-debug drm-backend >> "${LOG}/weston-planes.log" 2>&1 & d=$!; sleep 1; kill $d 2>/dev/null ) &
  PW_SAMPLER=$!
  return 0
}
psc_start_weston() {
  rm -f "${XDG_RUNTIME_DIR}/wayland-0" "${XDG_RUNTIME_DIR}/wayland-0.lock"
  # SDL and RetroArch use wayland-0. Weston 16 selects wayland-1 by default.
  LIBSEAT_BACKEND=builtin /usr/bin/weston --backend=drm --shell=desktop --idle-time=0 \
    --socket=wayland-0 --config=/tmp/lpsx-weston.ini --debug > "${LOG}/weston-psc.log" 2>&1 &
  LPSX_WESTON=$!
}
weston_mode_ready() {  # mode pattern, log, maximum seconds
  checks=0
  while [ "$checks" -lt $(($3 * 10)) ]; do
    kill -0 "${LPSX_WESTON}" 2>/dev/null || return 1
    if [ -S "${XDG_RUNTIME_DIR}/wayland-0" ] && grep -aqE "$1" "$2"; then return 0; fi
    sleep 0.1
    checks=$((checks + 1))
  done
  return 1
}
psc_weston_ready() {
  weston_mode_ready "^ +${MODE_SIZE}@[0-9.]+.*, current" "${LOG}/weston-psc.log" 8
}

# strike FILE: one more attempt in a row that showed no picture, counted in FILE; 0 = the
# second one. A single failure is not enough to give up: one crash (a resume, a power cut
# at the wrong moment) used to turn Weston 16 and SDL3 off for good, and with them the
# speed, the DualSense layout and RetroArch at 1080p. The count goes on a picture.
strike() {
  n=$(cat "$1" 2>/dev/null | tr -dc 0-9); n=$(( ${n:-0} + 1 ))
  echo "${n}" > "$1"; sync
  [ "${n}" -ge 2 ]
}
if [ -f "${SDL_MARK}" ]; then   # Weston came up but LPSX showed no picture with SDL3
  rm -f "${SDL_MARK}" "${PW_MARK}"
  if strike "${LPSX_HOME}/compositor/.strikes-sdl3"; then
    mv -f "${LPSX_HOME}/compositor/.strikes-sdl3" "${SDL_FAILED}"
    echo "sdl3: two boots in a row with it showed no picture: SDL 2.0.4 from now on (delete compositor/.failed-sdl3 to retry)"
  else
    echo "sdl3: the last boot with it showed no picture: trying it once more"
  fi
  sync
fi
if [ "${COMPOSITOR}" != stock ]; then
  if [ -f "${PW_MARK}" ]; then   # the last attempt never showed a picture
    v=$(head -1 "${PW_MARK}" | tr -dc 0-9)
    rm -f "${PW_MARK}"
    if [ -n "${v}" ] && strike "${LPSX_HOME}/compositor/.strikes-${v}"; then
      mv -f "${LPSX_HOME}/compositor/.strikes-${v}" "${LPSX_HOME}/compositor/.failed-${v}"
      echo "psc compositor ${v}: two attempts in a row showed no picture, skipped from now on (delete compositor/.failed-${v} to retry)"
    elif [ -n "${v}" ]; then
      echo "psc compositor ${v}: the last attempt showed no picture, trying it once more"
    fi
    sync
  fi
  for v in 16; do
    [ -n "${STARTED}" ] && break
    tar=$(pw_tar "${v}") || continue
    [ -f "${LPSX_HOME}/compositor/.failed-${v}" ] && { echo "psc compositor ${v}: skipped (.failed-${v})"; continue; }
    try_psc_weston "${v}" "${tar}" && STARTED=psc
  done
fi
if [ -z "${STARTED}" ] && [ "${DISPLAY_MODE}" != 720p ]; then
  echo "display ${DISPLAY_MODE}: restarting stock weston at ${MODE_SIZE}"
  weston_custom "${LOG}/weston.log"
  if weston_up 6 && sleep 1 && grep -aq "mode ${MODE_SIZE}.*current" "${LOG}/weston.log"; then
    echo "weston ${DISPLAY_MODE} up (${LPSX_WESTON}): $(grep -a "mode ${MODE_SIZE}" "${LOG}/weston.log" | head -1)"
    STARTED=stockcustom
  else
    echo "weston ${DISPLAY_MODE} failed: $(grep -aE '^ +mode |failed to set mode|atomic commit failed' "${LOG}/weston.log" | head -3), back to 720p"
    DISPLAY_MODE=720p; MODE_SIZE=1280x720
  fi
fi
[ -n "${STARTED}" ] || { weston_stock; DISPLAY_MODE=720p; MODE_SIZE=1280x720; }
export LPSX_DISPLAY="${DISPLAY_MODE:-720p}"
splash_on "${LPSX_DISPLAY}"   # back on the session's compositor (still up if it never stopped)
echo "compositor ready: $(cut -d' ' -f1 /proc/uptime) s since power-on"
case "${STARTED}" in psc) export LPSX_COMPOSITOR="weston${PW_VER}" ;; *) export LPSX_COMPOSITOR=stock ;; esac
# how to start the compositor again after a suspend (power.sh: the PowerVR / display
# driver cannot suspend under a running GL compositor, so it is stopped first)
write_weston_start() {
  { echo '#!/bin/sh'
  echo "export XDG_RUNTIME_DIR=${XDG_RUNTIME_DIR}"
  echo 'rm -f "${XDG_RUNTIME_DIR}/wayland-0" "${XDG_RUNTIME_DIR}/wayland-0.lock"'
  case "${STARTED}" in
    psc)
      echo 'chvt 1 2>/dev/null'
      [ -n "${WESTON_FORCE_RENDERER}" ] && echo 'export WESTON_FORCE_RENDERER=1'
      [ -n "${WESTON_DISABLE_ATOMIC}" ] && echo 'export WESTON_DISABLE_ATOMIC=1'
      echo "LIBSEAT_BACKEND=builtin /usr/bin/weston --backend=drm --shell=desktop --idle-time=0 --socket=wayland-0 --config=/tmp/lpsx-weston.ini > ${LOG}/weston-psc.log 2>&1 &" ;;
    stockcustom)
      echo "/usr/bin/weston-launch -u root -- --idle-time=4294967 --tty=1 --config=/tmp/lpsx-weston.ini > ${LOG}/weston.log 2>&1 &" ;;
    *) echo 'systemctl restart weston.service' ;;
  esac
  echo 'i=0; while [ $i -lt 100 ] && [ ! -S "${XDG_RUNTIME_DIR}/wayland-0" ]; do sleep 0.1; i=$((i + 1)); done; sleep 0.5'
  } > /tmp/lpsx-weston-start.sh
}
write_weston_start
# Sony's power manager runs /usr/bin/resume_run after every resume: it starts Sony's
# Weston and menu ("An error has occurred" over LPSX). For this session it runs LPSX's
# resume instead (bind mount from RAM, nothing on the eMMC changes), and it waits up to
# 15 s (default 5) for apps_okay: closing a game with its save takes a few seconds.
printf '#!/bin/sh\n/usr/bin/cpu_mode full 2>/dev/null\nsh /tmp/lpsx-power.sh resume resume_run\n' > /tmp/lpsx-resume_run
chmod 755 /tmp/lpsx-resume_run
mount --bind /tmp/lpsx-resume_run /usr/bin/resume_run && echo "resume_run: LPSX's for this session"
for d in /dev/shm/power /data/power; do [ -d "$d" ] && echo 15 > "$d/apps_timeout"; done
/usr/bin/wait_sdl

# console buttons: POWER suspends (handshake with the system power manager),
# RESET quits a running game. Only hand POWER to the system if the daemon runs.
rm -f /data/power/prepare_suspend /data/power/apps_okay
BUTTONS_PID=""
# POWER (Sony's suspend): power.sh, run by lpsx-buttons, pauses the processes that use
# the USB stick; it runs from RAM and the stick's writers are recorded for it
cp "${SCRIPTS}/power.sh" /tmp/lpsx-power.sh 2>/dev/null
if [ -x "${SCRIPTS}/lpsx-buttons" ] || chmod +x "${SCRIPTS}/lpsx-buttons" 2>/dev/null; then
  "${SCRIPTS}/lpsx-buttons" --log "${BUTTONS_LOG}" > /tmp/lpsx-buttons.out 2>&1 &
  BUTTONS_PID=$!
  # up to 5 s: the first start from a cold FAT32 stick took longer than 1 s (POWER then
  # stayed disabled for the whole session)
  i=0; while [ $i -lt 50 ] && ! grep -q ready /tmp/lpsx-buttons.out 2>/dev/null; do sleep 0.1; i=$((i + 1)); done
fi
# Power LED: Sony's start-up leaves green and red both on (orange, its "standby" colour) and
# only its power manager turns the red one off. lpsx-buttons drives the green one alone,
# so without this the LED stayed orange for the whole LPSX session.
echo 0 > /sys/class/leds/red/brightness 2>/dev/null
if [ -n "${BUTTONS_PID}" ] && grep -q ready /tmp/lpsx-buttons.out 2>/dev/null; then
  # POWER: Sony's suspend, when the session runs from RAM (above); otherwise ignored
  if [ "${LPSX_RAM}" = 1 ]; then
    echo 1 > /data/power/disable      # power manager suspends after our apps_okay
    echo "POWER: suspend enabled (session in RAM: ${RUN})"
  else
    echo 2 > /data/power/disable      # ignored: unplug to turn off
    echo "POWER: ignored (session not in RAM: debug/no-power-suspend, or the copy to RAM failed)"
  fi
  echo "buttons daemon running (${BUTTONS_PID})"
else
  echo 2 > /data/power/disable        # no daemon: keep POWER ignored
  echo "buttons daemon not running"
fi

# kernel messages to the USB, one write per line (the stick is exFAT over FUSE: a file's
# size is only committed when it is closed, so a long-open log would be lost if the
# kernel dies; each >> opens and closes it). Driver oopses before a crash land here.
# busybox dmesg has no -w: /proc/kmsg blocks until the next message (the ring buffer so
# far goes first, from dmesg)
dmesg > "${LOG}/kernel.log" 2>/dev/null
( while IFS= read -r kl; do printf '%s\n' "$kl" >> "${LOG}/kernel.log"; sync; done < /proc/kmsg ) &
KLOG_PID=$!
echo "${KLOG_PID}" >> /tmp/lpsx-usb-writers.pids
# Sony's power manager (power_manage: POWER -> prepare_suspend / apps_okay -> suspend to
# RAM) logs to /tmp/power.log: copied to the USB line by line, for the POWER button
( tail -f /tmp/power.log 2>/dev/null | while IFS= read -r pl; do printf '%s %s\n' "$(date +%T)" "$pl" >> "${LOG}/power.log"; sync; done ) &
echo $! >> /tmp/lpsx-usb-writers.pids

# 2. LPSX session
# the one-shot marker only guards the window until a frame is on screen: LPSX writes
# /tmp/lpsx-presented after its first swap; a normal power-off later is not a failure
rm -f /tmp/lpsx-presented /tmp/lpsx-splash-shown /tmp/lpsx-boot-splash
# The boot splash goes when LPSX's own is on screen (/tmp/lpsx-splash-shown, written
# after its second frame), or after 30 s whatever happens. While it is up LPSX skips its
# fade-in from black (/tmp/lpsx-boot-splash): the same picture is already there.
if [ -f /tmp/lpsx-splash.sh ] || pidof sdl_display >/dev/null 2>&1; then
  : > /tmp/lpsx-boot-splash
  ( i=0; while [ $i -lt 300 ] && [ ! -f /tmp/lpsx-splash-shown ] && [ ! -f /tmp/lpsx-presented ]; do sleep 0.1; i=$((i + 1)); done
    sleep 0.2; killall -s TERM sdl_display 2>/dev/null ) &
fi
if [ -f "${PW_MARK}" ]; then
  ( i=0; while [ $i -lt 120 ]; do
      [ -f /tmp/lpsx-presented ] && { rm -f "${PW_MARK}" "${SDL_MARK}" "${LPSX_HOME}"/compositor/.strikes-*; sync; echo "psc compositor: first frame presented${SDL_IN:+ (SDL3)}"; exit 0; }
      sleep 1; i=$((i + 1)); done ) &
fi
# A preview reuses the running compositor backend and overlay. The setting is
# only written by the frontend after the user confirms the new picture.
display_switch() {
  display_config "$1" || return 1
  requested_size=$(disp_mode_size "$1")
  echo "display: starting $1 at $(cut -d' ' -f1 /proc/uptime) s"
  if [ "${STARTED}" = psc ]; then
    pw_stop_weston
    psc_start_weston
    weston_mode_ready "^ +${requested_size}@[0-9.]+.*, current" "${LOG}/weston-psc.log" 8 || return 1
  else
    weston_custom "${LOG}/weston.log"
    weston_mode_ready "mode ${requested_size}.*current" "${LOG}/weston.log" 7 || return 1
    STARTED=stockcustom
    write_weston_start
  fi
  DISPLAY_MODE=$1
  export LPSX_DISPLAY="$1"
  echo "display: $1 ready at $(cut -d' ' -f1 /proc/uptime) s"
}
display_restore() {
  unset LPSX_DISPLAY_TRIAL
  restore_mode=$1
  while :; do
    display_switch "$restore_mode" && return 0
    if [ "$restore_mode" != 720p ]; then
      display_switch 720p && return 0
    fi
    echo "display: output unavailable, retrying LPSX after HDMI reconnect"
    sleep 2
  done
}

unset LPSX_DISPLAY_TRIAL
while :; do
  echo "starting the frontend: $(cut -d' ' -f1 /proc/uptime) s since power-on"
  LPSX_HOME="${LPSX_HOME}" sh "${SCRIPTS}/run.sh"
  SESSION_RC=$?
  echo "session ended: ${SESSION_RC}"
  if [ "${SESSION_RC}" = 14 ]; then
    requested=$(cat /tmp/lpsx-display-request 2>/dev/null)
    rm -f /tmp/lpsx-display-request
    if [ -n "$requested" ]; then
      previous_display=${DISPLAY_MODE}
      if display_switch "$requested"; then
        export LPSX_DISPLAY_TRIAL="$requested"
      else
        echo "display: $requested unavailable, restoring ${previous_display}"
        display_restore "${previous_display}"
      fi
    else
      display_restore "${previous_display:-720p}"
    fi
  elif [ "${SESSION_RC}" = 15 ]; then
    echo "display: frontend lost its window, restarting LPSX display"
    sleep 1
    if [ -n "${LPSX_DISPLAY_TRIAL}" ] && [ "$(setting display)" != "${LPSX_DISPLAY_TRIAL}" ]; then
      display_restore "${previous_display:-720p}"
    else
      display_restore "${DISPLAY_MODE}"
    fi
  elif [ "${SESSION_RC}" = 0 ] && [ -n "${LPSX_DISPLAY_TRIAL}" ] &&
       [ "$(setting display)" != "${LPSX_DISPLAY_TRIAL}" ]; then
    display_restore "${previous_display:-720p}"
  else
    break
  fi
done
sync
if [ -f /tmp/lpsx-resume-failed ]; then
  # the stick did not come back after a suspend: nothing of LPSX can start (it lives on
  # the stick). A restart finds it again, or ends in the stock menu when it is gone
  echo "resume failed (no stick): restarting the console"
  console_reboot
fi
if [ "${SESSION_RC}" = 13 ]; then   # "Restart and update": install what the frontend staged
  echo "update requested by the frontend"
  [ -n "${BUTTONS_PID}" ] && kill "${BUTTONS_PID}" 2>/dev/null
  update_install
  console_reboot
fi
if [ "${SESSION_RC}" = 16 ]; then
  echo "power off requested by the frontend"
  console_reboot standby
fi
if [ "${SESSION_RC}" = 12 ]; then   # Display settings changed: start over with the new setup
  echo "restart requested by the frontend"
  console_reboot
fi

# 3. stock Sony menu (internal games); power button handled by Sony's power manager
umount /usr/bin/resume_run 2>/dev/null   # Sony's resume again
[ -n "${BUTTONS_PID}" ] && kill "${BUTTONS_PID}" 2>/dev/null
echo "starting stock menu"
killall -s TERM sdl_display 2>/dev/null
weston_stock   # the Sony menu is laid out for 720p
/usr/bin/wait_sdl
rm -f /data/power/prepare_suspend /data/power/apps_okay
echo 1 > /data/power/disable
sync
cd /data/AppData/sony/pcsx
export PCSX_ESC_KEY=2
/usr/sony/bin/ui_menu --power-off-enable >> "${LOG}/ui_menu.log" 2>&1
echo "stock menu exited: $?"
sync
