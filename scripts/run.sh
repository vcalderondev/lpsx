#!/bin/sh
# Lumen session: frontend -> RetroArch -> back to the frontend, until the user
# exits the frontend (Select+Start).
#
# The frontend exits 10 after writing the launch request /tmp/lumen-launch
# (v2: "key=value" lines, see docs/settings-design.md 7.5; a v1 request is two
# lines, core and content). It exits 11 for an attract-mode demo: the game runs as
# an ephemeral session (saves in /tmp, removed afterwards) for demo_seconds or until
# a button is pressed (lumen-buttons --demo-watch), then the frontend comes back
# with --attract (the demo ended) or --focus-demo (the player pressed a button).
#
# Every finished normal (non-demo) session appends one line to the play log
# $LUMEN_HOME/profiles/<profile>/playlog.tsv, read by the frontend (src/stats.h):
#   <start epoch>\t<seconds>\t<system id>\t<content path>
#
# Optional $LUMEN_HOME/lumen.conf (sourced) can set:
#   RETROARCH            path to the retroarch binary (default: retroarch in PATH)
#   LUMEN_MAIN_SAVES     save folder of the "main" profile (empty: RetroArch decides)
#   LUMEN_MAIN_STATES    save-state folder of the "main" profile
#   LUMEN_CORE_OPT_DIR   folder holding RetroArch's <Core Name>/<Core Name>.opt
#                        (graphics presets are merged there; empty: not merged)
#   LUMEN_RESUME_SLOT    RetroArch save-state slot of "Save and exit" (default 9): every
#                        normal session starts on it, a resumed one loads it
#   run_retroarch()      function(core, content, logfile) to launch a game; it must
#                        apply the extra config in $LUMEN_RA_EXTRA (RetroArch cfg lines),
#                        pass --entryslot $LUMEN_RA_ENTRYSLOT when it is set (resume) and
#                        --set-shader $LUMEN_RA_SHADER when it is set (CRT filter)
#
# Save and exit (OPEN in a game, lumen-buttons): the state goes to the resume slot and
# /tmp/lumen-save-exit is left; after RetroArch exits the content is recorded in
# $LUMEN_HOME/profiles/<profile>/resume.tsv ("<content>\t<epoch>"), so the frontend asks
# "continue?" next time (launch request resume=1 -> --entryslot).
# Lumen's own emulators (launch request runner=native: the system's emulator in Settings >
# Library > Emulators, else its [launch] runner in systems/<id>.ini): lumen-play runs the
# game with $LUMEN_HOME/engines/lpsx-<engine>.so instead of RetroArch; its pause screen is
# Lumen's (lumen --dialog play, from lumen-buttons). A game it cannot run (lumen-play exits
# 3: no engine, or 5: the engine refused it, e.g. a chip or mapper it lacks; or an archive
# such as .zip, which lumen-play does not open) starts in the request's RetroArch core
# instead, when the request names one (core= a path, not "native").
# The PlayStation engine (lpsx-psx.so, an alpha) runs a game's recompiled port when
# $LPX_PSX_PORTS/<DISC-ID>/lpsx-psx-port.so exists and every other .cue in its emulator; a
# .chd or .pbp goes to RetroArch without trying it.
# Its states are its own format, so they live in <states>/native. Its save RAM is
# RetroArch's: the same <saves>/<content name>.srm, the same raw bytes (lumen_native_saves).
# With the CRT filter on (any level) it draws its own scanlines: --option video_scanlines=on.
# Homebrew apps (launch request kind=app): content is a native program, started from its
# folder with the frontend's video driver; its pid is in /tmp/lumen-app.pid (RESET / OPEN
# quit it, lumen-buttons).
LUMEN_HOME="${LUMEN_HOME:-$(cd "$(dirname "$0")" && pwd)}"
LOG="${LUMEN_HOME}/logs"
RETROARCH="${RETROARCH:-retroarch}"
LUMEN_MAIN_SAVES=""
LUMEN_MAIN_STATES=""
LUMEN_CORE_OPT_DIR=""
LUMEN_RESUME_SLOT=9
LUMEN_RA_EXTRA=/tmp/lumen-ra-extra.cfg
mkdir -p "${LOG}"
chmod +x "${LUMEN_HOME}/lumen" 2>/dev/null
[ -z "${XDG_RUNTIME_DIR}" ] && export XDG_RUNTIME_DIR=/run/user/0

slog() { echo "$*" >> "${LOG}/session.log"; }
# SDL (the frontend, homebrew apps) must leave a DualSense / DualShock 4 on Bluetooth in its
# simple report mode: "enhanced reports" switch the pad to a report this kernel cannot read,
# and RetroArch then gets no input from it until it reconnects.
export SDL_JOYSTICK_ENHANCED_REPORTS=0

# lumen_parse_launch FILE: sets L_CORE L_CONTENT L_SYSTEM L_TITLE L_PROFILE L_MODE
# L_DEMO_SECONDS L_GRAPHICS L_OPT_CORE_NAME L_CRT L_COVER; writes the opt.* pairs to /tmp/lumen-opt.kv
# and the ra.* pairs to /tmp/lumen-ra.kv ("key=value" lines). Fails without core/content.
lumen_parse_launch() {
  L_CORE=""; L_CONTENT=""; L_SYSTEM=""; L_TITLE=""; L_PROFILE=main; L_MODE=normal
  L_DEMO_SECONDS=60; L_GRAPHICS=""; L_OPT_CORE_NAME=""; L_RESUME=0; L_KIND=game; L_CRT=""
  L_COVER=""; L_RUNNER=retroarch; L_ENGINE=""
  : > /tmp/lumen-opt.kv; : > /tmp/lumen-ra.kv
  [ -f "$1" ] || return 1
  first="$(sed -n 1p "$1")"
  case "$first" in
    *=*)
      while IFS= read -r line || [ -n "$line" ]; do
        key=${line%%=*}; val=${line#*=}
        case "$key" in
          core) L_CORE=$val ;;
          content) L_CONTENT=$val ;;
          system) L_SYSTEM=$val ;;
          title) L_TITLE=$val ;;
          profile) L_PROFILE=$val ;;
          mode) L_MODE=$val ;;
          demo_seconds) L_DEMO_SECONDS=$val ;;
          graphics) L_GRAPHICS=$val ;;
          opt_core_name) L_OPT_CORE_NAME=$val ;;
          resume) L_RESUME=$val ;;
          kind) L_KIND=$val ;;
          crt) L_CRT=$val ;;
          cover) L_COVER=$val ;;
          runner) L_RUNNER=$val ;;
          engine) L_ENGINE=$val ;;
          opt.*) echo "${key#opt.}=${val}" >> /tmp/lumen-opt.kv ;;
          ra.*) echo "${key#ra.}=${val}" >> /tmp/lumen-ra.kv ;;
        esac
      done < "$1"
      ;;
    *)  # v1: core path, content path
      L_CORE=$first
      L_CONTENT="$(sed -n 2p "$1")"
      ;;
  esac
  case "$L_PROFILE" in *[!a-z0-9_-]*|"") L_PROFILE=main ;; esac
  case "$L_MODE" in demo) ;; *) L_MODE=normal ;; esac
  case "$L_DEMO_SECONDS" in *[!0-9]*|"") L_DEMO_SECONDS=60 ;; esac
  case "$L_RESUME" in 1) ;; *) L_RESUME=0 ;; esac
  case "$L_KIND" in app) ;; *) L_KIND=game ;; esac
  case "$L_RUNNER" in native) ;; *) L_RUNNER=retroarch ;; esac
  case "$L_ENGINE" in *[!a-z0-9_-]*) L_ENGINE="" ;; esac
  case "$L_CRT" in scanlines|soft|strong|scanlines-quality|soft-quality|strong-quality) ;; *) L_CRT="" ;; esac
  [ "$L_KIND" = app ] && [ -n "$L_CONTENT" ] && return 0
  [ -n "$L_CORE" ] && [ -n "$L_CONTENT" ]
}

# lumen_profile_dirs: L_SAVES / L_STATES of profile L_PROFILE ("main" keeps the
# folders from lumen.conf; empty = whatever RetroArch's own config says)
lumen_profile_dirs() {
  if [ "$L_PROFILE" != main ] && [ ! -d "${LUMEN_HOME}/profiles/${L_PROFILE}" ]; then
    slog "profile ${L_PROFILE} missing, using main"
    L_PROFILE=main
  fi
  if [ "$L_PROFILE" = main ]; then
    L_SAVES="${LUMEN_MAIN_SAVES}"; L_STATES="${LUMEN_MAIN_STATES}"
  else
    L_SAVES="${LUMEN_HOME}/profiles/${L_PROFILE}/saves"
    L_STATES="${LUMEN_HOME}/profiles/${L_PROFILE}/states"
    mkdir -p "$L_SAVES" "$L_STATES"
  fi
}

# lumen_kv_get KEY KVFILE: KV_VAL = value of KEY in a "key=value" file (last wins)
lumen_kv_get() {
  KV_VAL=""; kv_found=1
  while IFS= read -r kvl || [ -n "$kvl" ]; do
    [ "${kvl%%=*}" = "$1" ] && { KV_VAL=${kvl#*=}; kv_found=0; }
  done < "$2"
  return $kv_found
}

# lumen_merge_opt OPTFILE KVFILE: write the graphics preset's per-core options
# (opt.* pairs of the request) into RetroArch's <Core Name>.opt: declared keys are
# replaced, missing ones appended, every other line is kept. The first merge keeps
# the original file as <file>.lumen-bak. Sets L_OPT_FILE when the file was written.
lumen_merge_opt() {
  L_OPT_FILE=""
  [ -n "${LUMEN_CORE_OPT_DIR}" ] && [ -n "${L_OPT_CORE_NAME}" ] && [ -s "$2" ] || return 0
  mkdir -p "$(dirname "$1")" || return 1
  [ -f "$1" ] && [ ! -f "$1.lumen-bak" ] && cp "$1" "$1.lumen-bak"
  # merged in RAM: appending line by line on the stick (exFAT through FUSE) was one
  # open + write + close per option, and the result is usually what is already there
  mo=/tmp/lumen-opt.merge
  : > "$mo" || return 1
  seen="|"
  if [ -f "$1" ]; then
    while IFS= read -r line || [ -n "$line" ]; do
      case "$line" in
        *" ="*)
          key=${line%% =*}
          if lumen_kv_get "$key" "$2"; then
            echo "${key} = \"${KV_VAL}\"" >> "$mo"; seen="${seen}${key}|"; continue
          fi ;;
      esac
      echo "$line" >> "$mo"
    done < "$1"
  fi
  while IFS= read -r kvl || [ -n "$kvl" ]; do
    key=${kvl%%=*}
    case "$seen" in *"|${key}|"*) continue ;; esac
    lumen_kv_get "$key" "$2"
    echo "${key} = \"${KV_VAL}\"" >> "$mo"; seen="${seen}${key}|"
  done < "$2"
  L_OPT_FILE=$1
  # same preset as the last launch: nothing to write, nothing to sync
  if [ -f "$1" ] && cmp -s "$mo" "$1" 2>/dev/null; then rm -f "$mo"; return 0; fi
  cp "$mo" "$1.tmp" && mv -f "$1.tmp" "$1" || { L_OPT_FILE=""; return 1; }
  rm -f "$mo"
  sync
}

# lumen_build_ra_extra: RetroArch cfg lines that must win over its own config
# (profile save folders, the graphics preset's ra.* overrides, demo settings); it is
# handed over with --appendconfig. RetroArch keeps the FIRST copy of a key within one
# file, so these lines must never just be concatenated after its retroarch.cfg.
# The merged .opt needs no line here: RetroArch reads its per-core file by itself.
# CRT filter (request crt=scanlines|soft|strong, or <level>-quality when settings.ini has
# crt_shader=quality: the heavier maths): shaders on, before the ra.* lines so it wins, and
# the preset in LUMEN_RA_SHADER for run_retroarch's --set-shader (RetroArch 1.22 has no
# cfg key for the shader path: --set-shader acts as a global auto-shader preset).
# Audio output (Settings > Sound > Audio output, settings.ini audio_out): "auto" or empty is
# ALSA's default device (HDMI); "bt_<address without colons>" a Bluetooth headset or speaker
# (bluez-alsa, net.sh: used when it is connected, else the default); otherwise the id of an
# ALSA card (/proc/asound/cards, e.g. a USB headset or DAC). A device that is not there now
# falls back to the default. Sets LUMEN_AUDIO_DEV ("plughw:CARD=<id>,DEV=0",
# "bluealsa:DEV=<mac>,PROFILE=a2dp" or empty) for the frontend (AUDIODEV, SDL's ALSA backend)
# and RetroArch (audio_device), and ALSA_CONFIG_PATH for Bluetooth.
# bluez-alsa's ALSA plugin needs the Bluetooth package's own libraries (GLib...): its RUNPATH
# does not reach what its libraries need in turn, so a program that opens the Bluetooth
# output (RetroArch, a native port, the frontend) gets them on LD_LIBRARY_PATH.
LUMEN_LD_BASE="${LD_LIBRARY_PATH:-}"
lumen_audio_dev() {
  LUMEN_AUDIO_DEV=""; LUMEN_AUDIO_BT=""
  unset ALSA_CONFIG_PATH
  if [ -n "${LUMEN_LD_BASE}" ]; then export LD_LIBRARY_PATH="${LUMEN_LD_BASE}"; else unset LD_LIBRARY_PATH; fi
  ao=$(sed -n 's/^[[:space:]]*audio_out[[:space:]]*=[[:space:]]*\([A-Za-z0-9_]*\).*/\1/p' "${LUMEN_HOME}/settings.ini" 2>/dev/null | tail -1)
  case "${ao}" in
    ""|auto) return 0 ;;
    bt_*) mac=$(echo "${ao#bt_}" | sed 's/../&:/g; s/:$//')
          if [ -f /tmp/lumen-bt/asound-bluealsa.conf ] && sh "${LUMEN_HOME}/net.sh" bt audio "${mac}" >/dev/null 2>&1; then
            LUMEN_AUDIO_DEV="bluealsa:DEV=${mac},PROFILE=a2dp"; LUMEN_AUDIO_BT=1
            export ALSA_CONFIG_PATH="/usr/share/alsa/alsa.conf:/tmp/lumen-bt/asound-bluealsa.conf"
            export LD_LIBRARY_PATH="${LUMEN_LD_BASE:+${LUMEN_LD_BASE}:}/tmp/lumen-bt/lib"
          else slog "audio: Bluetooth ${mac} not connected, default output"; fi
          return 0 ;;
  esac
  if grep -q "\[${ao} *\]" /proc/asound/cards 2>/dev/null; then LUMEN_AUDIO_DEV="plughw:CARD=${ao},DEV=0"
  else slog "audio: card ${ao} not present, default output"; fi
}
lumen_build_ra_extra() {
  : > "${LUMEN_RA_EXTRA}"
  lumen_audio_dev
  [ -n "${LUMEN_AUDIO_DEV}" ] && echo "audio_device = \"${LUMEN_AUDIO_DEV}\"" >> "${LUMEN_RA_EXTRA}"
  # A2DP buffers more than HDMI: a larger RetroArch buffer avoids crackles
  [ -n "${LUMEN_AUDIO_BT}" ] && echo 'audio_latency = "128"' >> "${LUMEN_RA_EXTRA}"
  # PlayStation: ports 1 and 2 are DualShocks (PCSX-ReARMed device 517), so the sticks of a
  # DualSense / DualShock 4 / USB pad are analog in the games that read them. Like the real
  # pad it starts in digital mode: the console's own pad and digital-only games are as before.
  if [ "$L_SYSTEM" = psx ]; then
    echo 'input_libretro_device_p1 = "517"' >> "${LUMEN_RA_EXTRA}"
    echo 'input_libretro_device_p2 = "517"' >> "${LUMEN_RA_EXTRA}"
  fi
  LUMEN_RA_SHADER=""
  if [ -n "$L_CRT" ]; then
    if [ -f "${LUMEN_HOME}/shaders/crt-lumen-${L_CRT}.glslp" ]; then
      LUMEN_RA_SHADER="${LUMEN_HOME}/shaders/crt-lumen-${L_CRT}.glslp"
      echo 'video_shader_enable = "true"' >> "${LUMEN_RA_EXTRA}"
    else
      slog "crt: ${LUMEN_HOME}/shaders/crt-lumen-${L_CRT}.glslp missing, game without the filter"
    fi
  fi
  export LUMEN_RA_SHADER
  [ -n "$L_SAVES" ] && echo "savefile_directory = \"${L_SAVES}\"" >> "${LUMEN_RA_EXTRA}"
  [ -n "$L_STATES" ] && echo "savestate_directory = \"${L_STATES}\"" >> "${LUMEN_RA_EXTRA}"
  if [ "${LUMEN_DISPLAY}" = 1080p ]; then   # boot.sh started Weston at 1920x1080
    echo 'video_fullscreen_x = "1920"' >> "${LUMEN_RA_EXTRA}"
    echo 'video_fullscreen_y = "1080"' >> "${LUMEN_RA_EXTRA}"
  fi
  if [ -f /tmp/lumen-ra.kv ]; then
    while IFS= read -r kvl || [ -n "$kvl" ]; do
      [ -n "$kvl" ] && echo "${kvl%%=*} = \"${kvl#*=}\"" >> "${LUMEN_RA_EXTRA}"
    done < /tmp/lumen-ra.kv
  fi
  if [ "$L_MODE" != demo ]; then   # Save and exit writes this slot (lumen-buttons SAVE_STATE)
    echo "state_slot = \"${LUMEN_RESUME_SLOT}\"" >> "${LUMEN_RA_EXTRA}"
    echo 'savestate_auto_index = "false"' >> "${LUMEN_RA_EXTRA}"
  fi
  # a resumed game loads its state as it starts (--entryslot): no "state loaded from
  # slot 9" over the first frames. That session keeps no save / load state messages.
  [ "$L_RESUME" = 1 ] && [ "$L_MODE" != demo ] && echo 'notification_show_save_state = "false"' >> "${LUMEN_RA_EXTRA}"
  if [ "$L_MODE" = demo ]; then   # ephemeral: nothing about the demo is kept
    for k in savestate_auto_save savestate_auto_load history_list_enable content_runtime_log \
             content_runtime_log_aggregate sort_savefiles_enable sort_savestates_enable \
             savefiles_in_content_dir savestates_in_content_dir; do
      echo "$k = \"false\"" >> "${LUMEN_RA_EXTRA}"
    done
  fi
  export LUMEN_RA_EXTRA
}

# lumen_run_demo: run the request as an ephemeral demo session; sets ARGS for the
# next frontend start (--focus-demo after a button press, --attract otherwise)
lumen_run_demo() {
  rm -rf /tmp/lumen-demo; mkdir -p /tmp/lumen-demo/saves /tmp/lumen-demo/states
  L_SAVES=/tmp/lumen-demo/saves; L_STATES=/tmp/lumen-demo/states
  lumen_build_ra_extra
  slog "demo: ${L_CONTENT} (system ${L_SYSTEM:-?}, ${L_DEMO_SECONDS} s, graphics ${L_GRAPHICS:-default})"
  run_retroarch "${L_CORE}" "${L_CONTENT}" "${LOG}/retroarch-demo.log" &
  RA_JOB=$!
  T=""
  if [ -x "${LUMEN_HOME}/lumen-buttons" ]; then
    "${LUMEN_HOME}/lumen-buttons" --demo-watch "${L_DEMO_SECONDS}" --pid "${RA_JOB}" --log "${LOG}/buttons.log"
    w=$?
  else   # fallback: timeout only
    ( sleep "${L_DEMO_SECONDS}"; killall -TERM retroarch 2>/dev/null; sleep 3; kill -TERM "${RA_JOB}" 2>/dev/null ) &
    T=$!; w=2
  fi
  wait "${RA_JOB}"
  [ -n "$T" ] && kill "$T" 2>/dev/null
  rm -rf /tmp/lumen-demo
  slog "demo end: watcher=${w}"
  case $w in 1) ARGS="--focus-demo" ;; *) ARGS="--attract" ;; esac
}

# lumen_discs: RA_CONTENT = what RetroArch loads. A game folder with several discs
# (disc 1 is launched: <id>.cue, the other discs <id2>.cue ... in Game.ini Discs=, or every
# .cue in the folder) becomes an .m3u playlist in /tmp named like disc 1 (same save and
# state names), so RetroArch can swap discs (OPEN). The disc count goes to /tmp/lumen-discs.
lumen_discs() {
  RA_CONTENT="${L_CONTENT}"; n=1
  case "${L_CONTENT}" in
    *.cue|*.CUE)
      dir=${L_CONTENT%/*}; base=${L_CONTENT##*/}; base=${base%.*}
      list=/tmp/lumen-m3u/${base}.m3u; mkdir -p /tmp/lumen-m3u; : > "${list}"
      discs=$(sed -n 's/^Discs=//p' "${dir}/Game.ini" 2>/dev/null | tr -d '\r' | tr ',' ' ')
      for d in ${discs}; do [ -f "${dir}/${d}.cue" ] && echo "${dir}/${d}.cue" >> "${list}"; done
      # no Discs= (or its ids are not the file names): every .cue in the folder, sorted
      [ "$(grep -c . "${list}")" -gt 1 ] || ls "${dir}"/*.cue "${dir}"/*.CUE 2>/dev/null | sort > "${list}"
      n=$(grep -c . "${list}")
      # the launched disc first (it is disc 1 in every layout Lumen builds)
      if [ "${n}" -gt 1 ] && grep -qxF "${L_CONTENT}" "${list}"; then RA_CONTENT=${list}; else n=1; fi ;;
    *.m3u|*.M3U) n=$(grep -c '^[^#]' "${L_CONTENT}" 2>/dev/null || echo 1) ;;
  esac
  echo "${n}" > /tmp/lumen-discs
  echo 1 > /tmp/lumen-disc-current
  [ "${n}" -gt 1 ] && slog "discs: ${n} (${RA_CONTENT})"
}

# lumen_playlog T0: append the session that started at T0 to the profile's play log
lumen_playlog() {
  case "$1" in ''|*[!0-9]*) return 0 ;; esac
  pl_now=$(date +%s)
  case "$pl_now" in ''|*[!0-9]*) return 0 ;; esac
  pl_secs=$(( pl_now - $1 ))
  # under 10 s is a failed start, not a session; over 30 days the clock jumped (NTP)
  [ "$pl_secs" -ge 10 ] && [ "$pl_secs" -le 2592000 ] || return 0
  pl_dir="${LUMEN_HOME}/profiles/${L_PROFILE}"
  mkdir -p "$pl_dir" || return 0
  pl_sys=$(printf '%s' "$L_SYSTEM" | tr -d '\t\r\n')
  pl_con=$(printf '%s' "$L_CONTENT" | tr -d '\t\r\n')
  printf '%s\t%s\t%s\t%s\n' "$1" "$pl_secs" "$pl_sys" "$pl_con" >> "${pl_dir}/playlog.tsv" ||
    slog "play log write failed"
}

run_retroarch() {  # core content logfile
  "${RETROARCH}" --appendconfig "${LUMEN_RA_EXTRA}" ${LUMEN_RA_ENTRYSLOT:+--entryslot "${LUMEN_RA_ENTRYSLOT}"} \
    ${LUMEN_RA_SHADER:+--set-shader "${LUMEN_RA_SHADER}"} -L "$1" "$2" > "$3" 2>&1
}

# lumen_resume_mark T0REF: after Save and exit, record the content in the profile's
# resume.tsv (one line per content, the newest wins). With a known state folder the
# slot's file must be newer than the launch, else the save did not happen.
lumen_resume_mark() {
  [ -f /tmp/lumen-save-exit ] || return 0
  rm -f /tmp/lumen-save-exit
  rm_base=${L_CONTENT##*/}; rm_base=${rm_base%.*}
  if [ -n "$L_STATES" ] && [ -d "$L_STATES" ]; then
    found=$(find "$L_STATES" -name "${rm_base}.state${LUMEN_RESUME_SLOT}" -newer "$1" 2>/dev/null | head -1)
    if [ -z "$found" ]; then slog "save and exit: no new ${rm_base}.state${LUMEN_RESUME_SLOT} in ${L_STATES}, not marked"; return 0; fi
  fi
  rm_dir="${LUMEN_HOME}/profiles/${L_PROFILE}"
  mkdir -p "$rm_dir" || return 0
  rm_con=$(printf '%s' "$L_CONTENT" | tr -d '\t\r\n')
  rm_tab=$(printf '\t')
  { [ -f "$rm_dir/resume.tsv" ] && grep -vF "${rm_con}${rm_tab}" "$rm_dir/resume.tsv"
    printf '%s\t%s\n' "$rm_con" "$(date +%s)"; } > "$rm_dir/resume.tsv.tmp" &&
    mv -f "$rm_dir/resume.tsv.tmp" "$rm_dir/resume.tsv"
  sync
  slog "save and exit: ${rm_con} (slot ${LUMEN_RESUME_SLOT})"
}

# lumen_native_saves: before Lumen's emulator runs a game, the save RAM RetroArch wrote for
# it. Both use <saves>/<content name>.srm in the same raw format (lpsx-nes writes fceumm's
# 8 KB of battery RAM, lpsx-snes snes9x's 1 KB << the header's size byte), so no conversion:
# the file is used as it is, and a copy is kept once in <saves>/retroarch-backup/ (never
# overwritten or removed). A save RetroArch sorted into a core folder (<saves>/<core
# name>/, sort_savefiles_enable) is copied up to <saves>/, where both read it; the original
# stays. Fails (the game then runs in RetroArch) when the backup cannot be written.
lumen_native_saves() {
  [ -n "${L_SAVES}" ] && [ -d "${L_SAVES}" ] || return 0
  ns_base=${L_CONTENT##*/}; ns_base=${ns_base%.*}
  ns_srm="${L_SAVES}/${ns_base}.srm"
  ns_bak="${L_SAVES}/retroarch-backup"
  if [ ! -f "${ns_srm}" ]; then
    for ns_f in "${L_SAVES}"/*/"${ns_base}.srm"; do
      [ -f "${ns_f}" ] || continue
      case "${ns_f}" in "${ns_bak}"/*) continue ;; esac
      cp "${ns_f}" "${ns_srm}.tmp" && mv -f "${ns_srm}.tmp" "${ns_srm}" &&
        slog "native: save RAM ${ns_f} copied to ${ns_srm} (the original stays)"
      break
    done
  fi
  [ -f "${ns_srm}" ] || return 0
  [ -f "${ns_bak}/${ns_base}.srm" ] && return 0
  if mkdir -p "${ns_bak}" && cp "${ns_srm}" "${ns_bak}/${ns_base}.srm.tmp" &&
     mv -f "${ns_bak}/${ns_base}.srm.tmp" "${ns_bak}/${ns_base}.srm"; then
    sync
    slog "native: RetroArch's save RAM kept in ${ns_bak}/${ns_base}.srm"
    return 0
  fi
  rm -f "${ns_bak}/${ns_base}.srm.tmp"
  slog "native: cannot keep a copy of ${ns_srm} in ${ns_bak}"
  return 1
}

# lumen_run_native: the game in lumen-play with the system's engine; returns lumen-play's
# exit code (3: no engine, 5: the engine refused the game; the reason is in
# logs/lumen-play.log). Sets L_STATES to the native states folder.
lumen_run_native() {
  lp_bin="${LUMEN_HOME}/lumen-play"
  lp_eng="${L_ENGINE:-${L_SYSTEM}}"
  # its states are not RetroArch's: a folder of their own (also what lumen_resume_mark checks)
  L_STATES="${L_STATES:-${LUMEN_HOME}/profiles/${L_PROFILE}/states}/native"
  mkdir -p "${L_STATES}"
  [ -n "${L_SAVES}" ] && mkdir -p "${L_SAVES}"
  chmod +x "${lp_bin}" 2>/dev/null
  [ -x "${lp_bin}" ] || { cp -f "${lp_bin}" /tmp/lumen-play-bin && chmod +x /tmp/lumen-play-bin && lp_bin=/tmp/lumen-play-bin; }
  slog "native: ${L_CONTENT} (engine ${lp_eng}, profile ${L_PROFILE}, states ${L_STATES}${LUMEN_RA_ENTRYSLOT:+, resume slot ${LUMEN_RA_ENTRYSLOT}})"
  rm -f /tmp/lumen-play.pid
  # lpsx-psx.so: a game's recompiled port is <ports>/<DISC-ID>/lpsx-psx-port.so
  LPX_PSX_PORTS="${LPX_PSX_PORTS:-/media/games/psx-native}" \
  SDL_VIDEODRIVER="${SDL_VIDEODRIVER:-wayland}" "${lp_bin}" --fullscreen \
    --engines "${LUMEN_HOME}/engines" --core "${lp_eng}" --title "${L_TITLE}" \
    ${L_SAVES:+--save-dir "${L_SAVES}"} --state-dir "${L_STATES}" \
    --slot "${LUMEN_RESUME_SLOT}" ${LUMEN_RA_ENTRYSLOT:+--entryslot "${LUMEN_RA_ENTRYSLOT}"} \
    --pidfile /tmp/lumen-play.pid --controller-db "${LUMEN_HOME}/gamecontrollerdb.txt" \
    ${L_CRT:+--option video_scanlines=on} \
    "${L_CONTENT}" > "${LOG}/lumen-play.log" 2>&1
  lp_rc=$?
  slog "lumen-play exit=${lp_rc}"
  [ "${lp_rc}" = 0 ] || slog "native: lumen-play failed, see logs/lumen-play.log"
  rm -f /tmp/lumen-play.pid /tmp/lumen-play-bin
  return "${lp_rc}"
}

# lumen_run_app: a native homebrew program (kind=app), from its own folder. FAT32 sticks
# may not keep the exec bit: the program then runs from a copy in /tmp.
lumen_run_app() {
  app_dir=${L_CONTENT%/*}; app_bin=${L_CONTENT}
  if [ ! -x "$app_bin" ]; then
    chmod +x "$app_bin" 2>/dev/null
    [ -x "$app_bin" ] || { cp -f "$app_bin" /tmp/lumen-app-bin && chmod +x /tmp/lumen-app-bin && app_bin=/tmp/lumen-app-bin; }
  fi
  slog "app: ${L_CONTENT} (${L_TITLE:-?})"
  ( cd "$app_dir" && LUMEN_APP_DIR="$app_dir" SDL_VIDEODRIVER="${SDL_VIDEODRIVER:-wayland}" exec "$app_bin" ) \
    > "${LOG}/app.log" 2>&1 &
  app_pid=$!
  echo "$app_pid" > /tmp/lumen-app.pid
  wait "$app_pid"
  slog "app exit=$?"
  rm -f /tmp/lumen-app.pid /tmp/lumen-app-bin
}
[ -f "${LUMEN_HOME}/lumen.conf" ] && . "${LUMEN_HOME}/lumen.conf"

( while true; do sleep 3; sync; done ) &
SYNCER=$!
echo "${SYNCER}" >> /tmp/lumen-usb-writers.pids
echo "lumen session $(date)" > "${LOG}/session.log"
# Kernel read-ahead of the stick: 2 MB instead of the default 128 KB. A game that streams
# from a disc image asks for it in small reads a second or two apart, and on a slow stick
# each of them takes ~200 ms (plus ~500 ms behind any small write): the emulation stopped
# ~300 ms every couple of seconds. With 2 MB the kernel reads ahead in long bursts, before
# the game needs the data. LUMEN_MOUNTS / LUMEN_SYS: for tests.
usb_readahead() {
  dev=$(awk -v h="${LUMEN_HOME}/" '$2 != "/" && index(h, $2 "/") == 1 && length($2) > n { n = length($2); d = $1 }
        END { print d }' "${LUMEN_MOUNTS:-/proc/mounts}" 2>/dev/null)
  blk=$(echo "${dev#/dev/}" | sed 's/[0-9]*$//')
  ra="${LUMEN_SYS:-/sys}/block/${blk}/queue/read_ahead_kb"
  [ -n "${blk}" ] && [ -w "${ra}" ] || return 0
  [ "$(cat "${ra}")" -ge 2048 ] 2>/dev/null && return 0
  echo 2048 > "${ra}" && slog "usb: read-ahead of ${blk} set to 2048 kB"
}
usb_readahead
# profiles deleted in the frontend whose background removal did not finish
rm -rf "${LUMEN_HOME}"/profiles/.trash-* 2>/dev/null

ARGS=""
# POWER (power.sh suspend) closes the game and the frontend and stops the compositor;
# /tmp/lumen-suspending stays until power.sh resume has started it again
suspend_wait() {
  [ -f /tmp/lumen-suspending ] || return 1
  slog "suspended: waiting for the resume"
  while [ -f /tmp/lumen-suspending ]; do sleep 0.5; done
  # the stick did not come back: boot.sh restarts the console
  [ -f /tmp/lumen-resume-failed ] && exit 3
  slog "resumed"
  return 0
}
while true; do
  suspend_wait
  rm -f /tmp/lumen-launch
  # ARGS is a single word or empty (--attract / --focus-demo)
  # keep the previous frontend log (benchmarks run before a game would be lost)
  [ -s "${LOG}/lumen.log" ] && mv -f "${LOG}/lumen.log" "${LOG}/lumen-prev.log"
  lumen_audio_dev
  [ -n "${LUMEN_AUDIO_DEV}" ] && export AUDIODEV="${LUMEN_AUDIO_DEV}" || unset AUDIODEV
  SDL_VIDEODRIVER="${SDL_VIDEODRIVER:-wayland}" "${LUMEN_HOME}/lumen" \
    --home "${LUMEN_HOME}" --log "${LOG}/lumen.log" ${ARGS}
  rc=$?
  ARGS=""
  slog "lumen exit=${rc}"
  # RESET in the dashboard (lumen-buttons): start the frontend again
  if [ -f /tmp/lumen-restart ]; then rm -f /tmp/lumen-restart; slog "dashboard restarted (RESET)"; continue; fi
  case "${rc}" in 10|11) ;; *) suspend_wait && continue; break ;; esac
  lumen_parse_launch /tmp/lumen-launch || { slog "launch request missing or invalid"; break; }
  # the exit code wins over the file
  if [ "${rc}" = "11" ]; then L_MODE=demo; else L_MODE=normal; fi
  L_OPT_FILE=""
  if [ -n "${L_OPT_CORE_NAME}" ]; then
    lumen_merge_opt "${LUMEN_CORE_OPT_DIR}/${L_OPT_CORE_NAME}/${L_OPT_CORE_NAME}.opt" /tmp/lumen-opt.kv ||
      slog "core options merge failed for ${L_OPT_CORE_NAME}"
    # game_specific_options: a <core>/<content name>.opt takes precedence over the preset
    gso=${L_CONTENT##*/}; gso="${LUMEN_CORE_OPT_DIR}/${L_OPT_CORE_NAME}/${gso%.*}.opt"
    [ -n "${LUMEN_CORE_OPT_DIR}" ] && [ -f "${gso}" ] &&
      slog "warning: ${gso} exists and overrides the graphics preset for this game"
  fi
  if [ "${L_MODE}" = demo ]; then
    lumen_run_demo
    continue
  fi
  lumen_profile_dirs
  if [ "${L_KIND}" = app ]; then
    t0=$(date +%s)
    lumen_run_app
    lumen_playlog "$t0"
    continue
  fi
  LUMEN_RA_ENTRYSLOT=""
  [ "${L_RESUME}" = 1 ] && LUMEN_RA_ENTRYSLOT=${LUMEN_RESUME_SLOT}
  export LUMEN_RA_ENTRYSLOT
  if [ "${L_RUNNER}" = native ]; then
    # nat_why: why RetroArch runs the game instead (empty: lumen-play ran it)
    nat_why=""
    case "${L_CONTENT##*.}" in [Zz][Ii][Pp]|7[Zz]) nat_why="lumen-play does not open .${L_CONTENT##*.} archives" ;; esac
    # Lumen's PlayStation engine reads .cue (and .m3u) discs only: lumen-play would load a
    # whole .chd or .pbp into memory before the engine refused it
    case "${L_SYSTEM}:${L_CONTENT##*.}" in psx:[Cc][Hh][Dd]|psx:[Pp][Bb][Pp]) nat_why="Lumen's PlayStation engine does not read .${L_CONTENT##*.} yet" ;; esac
    [ -z "${nat_why}" ] && { lumen_native_saves || nat_why="its save RAM could not be backed up"; }
    if [ -z "${nat_why}" ]; then
      nat_states=${L_STATES}
      rm -f /tmp/lumen-save-exit; : > /tmp/lumen-t0
      t0=$(date +%s)
      lumen_run_native
      case "$?" in
        3) nat_why="no engine lpsx-${L_ENGINE:-${L_SYSTEM}}.so" ;;
        5) nat_why="Lumen's emulator cannot run it yet" ;;
        126|127) nat_why="lumen-play cannot be started" ;;
      esac
      if [ -z "${nat_why}" ]; then
        lumen_resume_mark /tmp/lumen-t0
        lumen_playlog "$t0"
        continue
      fi
      L_STATES=${nat_states}   # RetroArch's own states folder again
    fi
    if [ "${L_CORE}" = native ] || [ ! -f "${L_CORE}" ]; then
      slog "native: ${nat_why}, and no RetroArch core to run it"
      continue
    fi
    slog "native: ${nat_why}: RetroArch (${L_CORE##*/}) runs the game"
  fi
  lumen_build_ra_extra
  # the game's cover for RetroArch's quick menu (Ozone's Lumen PSX theme reads it)
  LUMEN_RA_COVER=""
  [ -n "${L_COVER}" ] && [ -f "${L_COVER}" ] && LUMEN_RA_COVER=${L_COVER}
  export LUMEN_RA_COVER
  rm -f /tmp/lumen-save-exit; : > /tmp/lumen-t0
  slog "launch: ${L_CONTENT} (system ${L_SYSTEM:-?}, profile ${L_PROFILE}, saves ${L_SAVES:-default}, graphics ${L_GRAPHICS:-default}${L_CRT:+, crt ${L_CRT}}${L_OPT_FILE:+, options ${L_OPT_FILE}}${LUMEN_RA_ENTRYSLOT:+, resume slot ${LUMEN_RA_ENTRYSLOT}})"
  # a truncated copy is the usual reason a game never starts: keep its size in the log
  slog "content: $(wc -c < "${L_CONTENT}" 2>/dev/null || echo '?') bytes"
  t0=$(date +%s)
  lumen_discs
  run_retroarch "${L_CORE}" "${RA_CONTENT}" "${LOG}/retroarch.log"
  slog "retroarch exit=$?"
  lumen_resume_mark /tmp/lumen-t0
  lumen_playlog "$t0"
done

kill "${SYNCER}" 2>/dev/null
sync
# 12: the frontend asked for a restart (Display settings); boot.sh restarts the console
# 13: "Restart and update" (Settings > System): boot.sh installs the staged update first
[ "${rc}" = 12 ] && exit 12
[ "${rc}" = 13 ] && exit 13
exit 0
