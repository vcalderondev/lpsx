#!/bin/sh
# LPSX session: frontend -> RetroArch -> back to the frontend, until the user
# exits the frontend (Select+Start).
#
# The frontend exits 10 after writing the launch request /tmp/lpsx-launch
# (v2: "key=value" lines, see docs/settings-design.md 7.5; a v1 request is two
# lines, core and content). It exits 11 for an attract-mode demo: the game runs as
# an ephemeral session (saves in /tmp, removed afterwards) for demo_seconds or until
# a button is pressed (lpsx-buttons --demo-watch), then the frontend comes back
# with --attract (the demo ended) or --focus-demo (the player pressed a button).
#
# Every finished normal (non-demo) session appends one line to the play log
# $LPSX_HOME/profiles/<profile>/playlog.tsv, read by the frontend (src/stats.h):
#   <start epoch>\t<seconds>\t<system id>\t<content path>
# While a session runs, <profile>/session.open holds it and the time it was last seen
# alive, rewritten every minute (tmp + rename): a session cut by a power-off or a crash is
# added to the play log at the next start, up to its last minute (lpsx_session_recover).
#
# Optional $LPSX_HOME/lpsx.conf (sourced) can set:
#   RETROARCH            path to the retroarch binary (default: retroarch in PATH)
#   LPSX_MAIN_SAVES     save folder of the "main" profile (empty: RetroArch decides)
#   LPSX_MAIN_STATES    save-state folder of the "main" profile
#   LPSX_CORE_OPT_DIR   folder holding RetroArch's <Core Name>/<Core Name>.opt
#                        (graphics presets are merged there; empty: not merged)
#   LPSX_RESUME_SLOT    RetroArch save-state slot of "Save and exit" (default 9): every
#                        normal session starts on it, a resumed one loads it
#   run_retroarch()      function(core, content, logfile) to launch a game; it must
#                        apply the extra config in $LPSX_RA_EXTRA (RetroArch cfg lines),
#                        pass --entryslot $LPSX_RA_ENTRYSLOT when it is set (resume) and
#                        --set-shader $LPSX_RA_SHADER when it is set (CRT filter)
#
# Save and exit (OPEN in a game, lpsx-buttons): the state goes to the resume slot and
# /tmp/lpsx-save-exit is left; after RetroArch exits the content is recorded in
# $LPSX_HOME/profiles/<profile>/resume.tsv ("<content>\t<epoch>"), so the frontend asks
# "continue?" next time (launch request resume=1 -> --entryslot).
# LPSX's own emulators (launch request runner=native: the system's emulator in Settings >
# Library > Emulators, else its [launch] runner in systems/<id>.ini): lpsx-play runs the
# game with $LPSX_HOME/engines/lpsx-<engine>.so instead of RetroArch; its pause screen is
# LPSX's (lpsx --dialog play, from lpsx-buttons). A game it cannot run (lpsx-play exits
# 3: no engine, or 5: the engine refused it, e.g. a chip or mapper it lacks; or an archive
# such as .zip, which lpsx-play does not open) starts in the request's RetroArch core
# instead, when the request names one (core= a path, not "native").
# Its states are its own format, so they live in <states>/native. Its save RAM is
# RetroArch's: the same <saves>/<content name>.srm, the same raw bytes (lpsx_native_saves).
# With the CRT filter on (any level) it draws its own scanlines: --option video_scanlines=on.
# Homebrew apps (launch request kind=app): content is a native program, started from its
# folder with the frontend's video driver; its pid is in /tmp/lpsx-app.pid (RESET / OPEN
# quit it, lpsx-buttons).
LPSX_HOME="${LPSX_HOME:-$(cd "$(dirname "$0")" && pwd)}"
LOG="${LPSX_HOME}/logs"
RETROARCH="${RETROARCH:-retroarch}"
LPSX_MAIN_SAVES=""
LPSX_MAIN_STATES=""
LPSX_CORE_OPT_DIR=""
LPSX_RESUME_SLOT=9
LPSX_RA_EXTRA=/tmp/lpsx-ra-extra.cfg
mkdir -p "${LOG}"
chmod +x "${LPSX_HOME}/lpsx" 2>/dev/null
[ -z "${XDG_RUNTIME_DIR}" ] && export XDG_RUNTIME_DIR=/run/user/0

slog() { echo "$*" >> "${LOG}/session.log"; }
# SDL (the frontend, homebrew apps) must leave a DualSense / DualShock 4 on Bluetooth in its
# simple report mode: "enhanced reports" switch the pad to a report this kernel cannot read,
# and RetroArch then gets no input from it until it reconnects.
export SDL_JOYSTICK_ENHANCED_REPORTS=0

# lpsx_parse_launch FILE: sets L_CORE L_CONTENT L_SYSTEM L_TITLE L_PROFILE L_MODE
# L_DEMO_SECONDS L_GRAPHICS L_OPT_CORE_NAME L_CRT L_COVER; writes the opt.* pairs to /tmp/lpsx-opt.kv
# and the ra.* pairs to /tmp/lpsx-ra.kv ("key=value" lines). Fails without core/content.
lpsx_parse_launch() {
  L_CORE=""; L_CONTENT=""; L_SYSTEM=""; L_TITLE=""; L_PROFILE=main; L_MODE=normal
  L_DEMO_SECONDS=60; L_GRAPHICS=""; L_OPT_CORE_NAME=""; L_RESUME=0; L_KIND=game; L_CRT=""
  L_COVER=""; L_RUNNER=retroarch; L_ENGINE=""
  : > /tmp/lpsx-opt.kv; : > /tmp/lpsx-ra.kv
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
          opt.*) echo "${key#opt.}=${val}" >> /tmp/lpsx-opt.kv ;;
          ra.*) echo "${key#ra.}=${val}" >> /tmp/lpsx-ra.kv ;;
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

# lpsx_profile_dirs: L_SAVES / L_STATES of profile L_PROFILE ("main" keeps the
# folders from lpsx.conf; empty = whatever RetroArch's own config says)
lpsx_profile_dirs() {
  if [ "$L_PROFILE" != main ] && [ ! -d "${LPSX_HOME}/profiles/${L_PROFILE}" ]; then
    slog "profile ${L_PROFILE} missing, using main"
    L_PROFILE=main
  fi
  if [ "$L_PROFILE" = main ]; then
    L_SAVES="${LPSX_MAIN_SAVES}"; L_STATES="${LPSX_MAIN_STATES}"
  else
    L_SAVES="${LPSX_HOME}/profiles/${L_PROFILE}/saves"
    L_STATES="${LPSX_HOME}/profiles/${L_PROFILE}/states"
    mkdir -p "$L_SAVES" "$L_STATES"
  fi
}

# lpsx_kv_get KEY KVFILE: KV_VAL = value of KEY in a "key=value" file (last wins)
lpsx_kv_get() {
  KV_VAL=""; kv_found=1
  while IFS= read -r kvl || [ -n "$kvl" ]; do
    [ "${kvl%%=*}" = "$1" ] && { KV_VAL=${kvl#*=}; kv_found=0; }
  done < "$2"
  return $kv_found
}

# lpsx_merge_opt OPTFILE KVFILE: write the graphics preset's per-core options
# (opt.* pairs of the request) into RetroArch's <Core Name>.opt: declared keys are
# replaced, missing ones appended, every other line is kept. The first merge keeps
# the original file as <file>.lpsx-bak. Sets L_OPT_FILE when the file was written.
lpsx_merge_opt() {
  L_OPT_FILE=""
  [ -n "${LPSX_CORE_OPT_DIR}" ] && [ -n "${L_OPT_CORE_NAME}" ] && [ -s "$2" ] || return 0
  mkdir -p "$(dirname "$1")" || return 1
  [ -f "$1" ] && [ ! -f "$1.lpsx-bak" ] && cp "$1" "$1.lpsx-bak"
  # merged in RAM: appending line by line on the stick (exFAT through FUSE) was one
  # open + write + close per option, and the result is usually what is already there
  mo=/tmp/lpsx-opt.merge
  : > "$mo" || return 1
  seen="|"
  if [ -f "$1" ]; then
    while IFS= read -r line || [ -n "$line" ]; do
      case "$line" in
        *" ="*)
          key=${line%% =*}
          if lpsx_kv_get "$key" "$2"; then
            echo "${key} = \"${KV_VAL}\"" >> "$mo"; seen="${seen}${key}|"; continue
          fi ;;
      esac
      echo "$line" >> "$mo"
    done < "$1"
  fi
  while IFS= read -r kvl || [ -n "$kvl" ]; do
    key=${kvl%%=*}
    case "$seen" in *"|${key}|"*) continue ;; esac
    lpsx_kv_get "$key" "$2"
    echo "${key} = \"${KV_VAL}\"" >> "$mo"; seen="${seen}${key}|"
  done < "$2"
  L_OPT_FILE=$1
  # same preset as the last launch: nothing to write, nothing to sync
  if [ -f "$1" ] && cmp -s "$mo" "$1" 2>/dev/null; then rm -f "$mo"; return 0; fi
  cp "$mo" "$1.tmp" && mv -f "$1.tmp" "$1" || { L_OPT_FILE=""; return 1; }
  rm -f "$mo"
  sync
}

# lpsx_build_ra_extra: RetroArch cfg lines that must win over its own config
# (profile save folders, the graphics preset's ra.* overrides, demo settings); it is
# handed over with --appendconfig. RetroArch keeps the FIRST copy of a key within one
# file, so these lines must never just be concatenated after its retroarch.cfg.
# The merged .opt needs no line here: RetroArch reads its per-core file by itself.
# CRT filter (request crt=scanlines|soft|strong, or <level>-quality when settings.ini has
# crt_shader=quality: the heavier maths): shaders on, before the ra.* lines so it wins, and
# the preset in LPSX_RA_SHADER for run_retroarch's --set-shader (RetroArch 1.22 has no
# cfg key for the shader path: --set-shader acts as a global auto-shader preset).
# Audio output (Settings > Sound > Audio output, settings.ini audio_out): "auto" or empty is
# ALSA's default device (HDMI); "bt_<address without colons>" a Bluetooth headset or speaker
# (bluez-alsa, net.sh: used when it is connected, else the default); otherwise the id of an
# ALSA card (/proc/asound/cards, e.g. a USB headset or DAC). A device that is not there now
# falls back to the default. Sets LPSX_AUDIO_DEV ("plughw:CARD=<id>,DEV=0",
# "bluealsa:DEV=<mac>,PROFILE=a2dp" or empty) for the frontend (AUDIODEV, SDL's ALSA backend)
# and RetroArch (audio_device), and ALSA_CONFIG_PATH for Bluetooth.
# bluez-alsa's ALSA plugin needs the Bluetooth package's own libraries (GLib...): its RUNPATH
# does not reach what its libraries need in turn, so a program that opens the Bluetooth
# output (RetroArch, a native port, the frontend) gets them on LD_LIBRARY_PATH.
LPSX_LD_BASE="${LD_LIBRARY_PATH:-}"
lpsx_audio_dev() {
  LPSX_AUDIO_DEV=""; LPSX_AUDIO_BT=""
  unset ALSA_CONFIG_PATH
  if [ -n "${LPSX_LD_BASE}" ]; then export LD_LIBRARY_PATH="${LPSX_LD_BASE}"; else unset LD_LIBRARY_PATH; fi
  ao=$(sed -n 's/^[[:space:]]*audio_out[[:space:]]*=[[:space:]]*\([A-Za-z0-9_]*\).*/\1/p' "${LPSX_HOME}/settings.ini" 2>/dev/null | tail -1)
  case "${ao}" in
    ""|auto) return 0 ;;
    bt_*) mac=$(printf '%s' "${ao#bt_}" | tr 'a-f' 'A-F' | sed 's/../&:/g; s/:$//')
          if [ -f /tmp/lpsx-bt/asound-bluealsa.conf ] && sh "${LPSX_HOME}/net.sh" bt audio "${mac}" >/dev/null 2>&1; then
            LPSX_AUDIO_DEV="bluealsa:DEV=${mac},PROFILE=a2dp"; LPSX_AUDIO_BT=1
            export ALSA_CONFIG_PATH="/usr/share/alsa/alsa.conf:/tmp/lpsx-bt/asound-bluealsa.conf"
            export LD_LIBRARY_PATH="${LPSX_LD_BASE:+${LPSX_LD_BASE}:}/tmp/lpsx-bt/lib"
          else slog "audio: Bluetooth ${mac} not connected, default output"; fi
          return 0 ;;
  esac
  if grep -q "\[${ao} *\]" /proc/asound/cards 2>/dev/null; then LPSX_AUDIO_DEV="plughw:CARD=${ao},DEV=0"
  else slog "audio: card ${ao} not present, default output"; fi
}
lpsx_build_ra_extra() {
  : > "${LPSX_RA_EXTRA}"
  lpsx_audio_dev
  [ -n "${LPSX_AUDIO_DEV}" ] && echo "audio_device = \"${LPSX_AUDIO_DEV}\"" >> "${LPSX_RA_EXTRA}"
  # Leave some headroom for A2DP without adding a long queue ahead of the speaker.
  [ -n "${LPSX_AUDIO_BT}" ] && echo 'audio_latency = "48"' >> "${LPSX_RA_EXTRA}"
  # PlayStation: ports 1 and 2 are DualShocks (PCSX-ReARMed device 517), so the sticks of a
  # DualSense / DualShock 4 / USB pad are analog in the games that read them. Like the real
  # pad it starts in digital mode: the console's own pad and digital-only games are as before.
  if [ "$L_SYSTEM" = psx ]; then
    echo 'input_libretro_device_p1 = "517"' >> "${LPSX_RA_EXTRA}"
    echo 'input_libretro_device_p2 = "517"' >> "${LPSX_RA_EXTRA}"
  fi
  LPSX_RA_SHADER=""
  if [ -n "$L_CRT" ]; then
    if [ -f "${LPSX_HOME}/shaders/crt-lpsx-${L_CRT}.glslp" ]; then
      LPSX_RA_SHADER="${LPSX_HOME}/shaders/crt-lpsx-${L_CRT}.glslp"
      echo 'video_shader_enable = "true"' >> "${LPSX_RA_EXTRA}"
    else
      slog "crt: ${LPSX_HOME}/shaders/crt-lpsx-${L_CRT}.glslp missing, game without the filter"
    fi
  fi
  export LPSX_RA_SHADER
  [ -n "$L_SAVES" ] && echo "savefile_directory = \"${L_SAVES}\"" >> "${LPSX_RA_EXTRA}"
  [ -n "$L_STATES" ] && echo "savestate_directory = \"${L_STATES}\"" >> "${LPSX_RA_EXTRA}"
  case "${LPSX_DISPLAY}" in
    1080p) target_size=1920x1080 ;;
    640x480|720x480|800x600|1024x768|1280x960) target_size=${LPSX_DISPLAY} ;;
    *) target_size="" ;;
  esac
  if [ -n "${target_size}" ]; then
    printf 'video_fullscreen_x = "%s"\nvideo_fullscreen_y = "%s"\n' \
      "${target_size%x*}" "${target_size#*x}" >> "${LPSX_RA_EXTRA}"
  fi
  if [ -f /tmp/lpsx-ra.kv ]; then
    while IFS= read -r kvl || [ -n "$kvl" ]; do
      [ -n "$kvl" ] && echo "${kvl%%=*} = \"${kvl#*=}\"" >> "${LPSX_RA_EXTRA}"
    done < /tmp/lpsx-ra.kv
  fi
  if [ "$L_MODE" != demo ]; then   # Save and exit writes this slot (lpsx-buttons SAVE_STATE)
    echo "state_slot = \"${LPSX_RESUME_SLOT}\"" >> "${LPSX_RA_EXTRA}"
    echo 'savestate_auto_index = "false"' >> "${LPSX_RA_EXTRA}"
  fi
  # a resumed game loads its state as it starts (--entryslot): no "state loaded from
  # slot 9" over the first frames. That session keeps no save / load state messages.
  [ "$L_RESUME" = 1 ] && [ "$L_MODE" != demo ] && echo 'notification_show_save_state = "false"' >> "${LPSX_RA_EXTRA}"
  if [ "$L_MODE" = demo ]; then   # ephemeral: nothing about the demo is kept
    for k in savestate_auto_save savestate_auto_load history_list_enable content_runtime_log \
             content_runtime_log_aggregate sort_savefiles_enable sort_savestates_enable \
             savefiles_in_content_dir savestates_in_content_dir; do
      echo "$k = \"false\"" >> "${LPSX_RA_EXTRA}"
    done
  fi
  export LPSX_RA_EXTRA
}

# lpsx_run_demo: run the request as an ephemeral demo session; sets ARGS for the
# next frontend start (--focus-demo after a button press, --attract otherwise)
lpsx_run_demo() {
  rm -rf /tmp/lpsx-demo; mkdir -p /tmp/lpsx-demo/saves /tmp/lpsx-demo/states
  L_SAVES=/tmp/lpsx-demo/saves; L_STATES=/tmp/lpsx-demo/states
  lpsx_build_ra_extra
  slog "demo: ${L_CONTENT} (system ${L_SYSTEM:-?}, ${L_DEMO_SECONDS} s, graphics ${L_GRAPHICS:-default})"
  run_retroarch "${L_CORE}" "${L_CONTENT}" "${LOG}/retroarch-demo.log" &
  RA_JOB=$!
  T=""
  if [ -x "${LPSX_HOME}/lpsx-buttons" ]; then
    "${LPSX_HOME}/lpsx-buttons" --demo-watch "${L_DEMO_SECONDS}" --pid "${RA_JOB}" --log "${LOG}/buttons.log"
    w=$?
  else   # fallback: timeout only
    ( sleep "${L_DEMO_SECONDS}"; killall -TERM retroarch 2>/dev/null; sleep 3; kill -TERM "${RA_JOB}" 2>/dev/null ) &
    T=$!; w=2
  fi
  wait "${RA_JOB}"
  [ -n "$T" ] && kill "$T" 2>/dev/null
  rm -rf /tmp/lpsx-demo
  slog "demo end: watcher=${w}"
  case $w in 1) ARGS="--focus-demo" ;; *) ARGS="--attract" ;; esac
}

# lpsx_discs: RA_CONTENT = what RetroArch loads. A game folder with several discs
# (disc 1 is launched: <id>.cue, the other discs <id2>.cue ... in Game.ini Discs=, or every
# .cue in the folder) becomes an .m3u playlist in /tmp named like disc 1 (same save and
# state names), so RetroArch can swap discs (OPEN). The disc count goes to /tmp/lpsx-discs.
lpsx_discs() {
  RA_CONTENT="${L_CONTENT}"; n=1
  case "${L_CONTENT}" in
    *.cue|*.CUE)
      dir=${L_CONTENT%/*}; base=${L_CONTENT##*/}; base=${base%.*}
      list=/tmp/lpsx-m3u/${base}.m3u; mkdir -p /tmp/lpsx-m3u; : > "${list}"
      discs=$(sed -n 's/^Discs=//p' "${dir}/Game.ini" 2>/dev/null | tr -d '\r' | tr ',' ' ')
      for d in ${discs}; do [ -f "${dir}/${d}.cue" ] && echo "${dir}/${d}.cue" >> "${list}"; done
      # no Discs= (or its ids are not the file names): every .cue in the folder, sorted
      [ "$(grep -c . "${list}")" -gt 1 ] || ls "${dir}"/*.cue "${dir}"/*.CUE 2>/dev/null | sort > "${list}"
      n=$(grep -c . "${list}")
      # the launched disc first (it is disc 1 in every layout LPSX builds)
      if [ "${n}" -gt 1 ] && grep -qxF "${L_CONTENT}" "${list}"; then RA_CONTENT=${list}; else n=1; fi ;;
    *.m3u|*.M3U) n=$(grep -c '^[^#]' "${L_CONTENT}" 2>/dev/null || echo 1) ;;
  esac
  echo "${n}" > /tmp/lpsx-discs
  echo 1 > /tmp/lpsx-disc-current
  [ "${n}" -gt 1 ] && slog "discs: ${n} (${RA_CONTENT})"
}

# lpsx_playlog T0: append the session that started at T0 to the profile's play log
lpsx_playlog() {
  case "$1" in ''|*[!0-9]*) return 0 ;; esac
  pl_now=$(date +%s)
  case "$pl_now" in ''|*[!0-9]*) return 0 ;; esac
  pl_secs=$(( pl_now - $1 ))
  # under 10 s is a failed start, not a session; over 30 days the clock jumped (NTP)
  [ "$pl_secs" -ge 10 ] && [ "$pl_secs" -le 2592000 ] || return 0
  pl_dir="${LPSX_HOME}/profiles/${L_PROFILE}"
  mkdir -p "$pl_dir" || return 0
  pl_sys=$(printf '%s' "$L_SYSTEM" | tr -d '\t\r\n')
  pl_con=$(printf '%s' "$L_CONTENT" | tr -d '\t\r\n')
  printf '%s\t%s\t%s\t%s\n' "$1" "$pl_secs" "$pl_sys" "$pl_con" >> "${pl_dir}/playlog.tsv" ||
    slog "play log write failed"
}

# lpsx_session_open T0: the session that started at T0 is running. A heartbeat rewrites
# session.open every minute (start, system, content, now), never half-written; closed by
# lpsx_session_close, which removes it (lpsx_playlog writes the finished session)
SO_PID=""
lpsx_session_open() {
  case "$1" in ''|*[!0-9]*) return 0 ;; esac
  so_dir="${LPSX_HOME}/profiles/${L_PROFILE}"
  mkdir -p "$so_dir" || return 0
  so_head=$(printf '%s\t%s\t%s' "$1" "$(printf '%s' "$L_SYSTEM" | tr -d '\t\r\n')" "$(printf '%s' "$L_CONTENT" | tr -d '\t\r\n')")
  ( while :; do
      printf '%s\t%s\n' "$so_head" "$(date +%s)" > "${so_dir}/session.open.tmp" &&
        mv -f "${so_dir}/session.open.tmp" "${so_dir}/session.open"
      sleep 60
    done ) &
  SO_PID=$!
}
lpsx_session_close() {
  [ -n "${SO_PID}" ] && { kill "${SO_PID}" 2>/dev/null; wait "${SO_PID}" 2>/dev/null; }
  SO_PID=""
  rm -f "${LPSX_HOME}/profiles/${L_PROFILE}/session.open" "${LPSX_HOME}/profiles/${L_PROFILE}/session.open.tmp"
}

# lpsx_session_recover: sessions left open by a power-off or a crash, into their play log
lpsx_session_recover() {
  tab=$(printf '\t')
  for so_f in "${LPSX_HOME}"/profiles/*/session.open; do
    [ -f "$so_f" ] || continue
    IFS="$tab" read -r r_t0 r_sys r_con r_last < "$so_f"
    rm -f "$so_f" "${so_f}.tmp"
    case "${r_t0}" in ''|*[!0-9]*) continue ;; esac
    case "${r_last}" in ''|*[!0-9]*) continue ;; esac
    r_secs=$(( r_last - r_t0 ))
    [ "$r_secs" -ge 10 ] && [ "$r_secs" -le 2592000 ] || continue
    printf '%s\t%s\t%s\t%s\n' "$r_t0" "$r_secs" "$r_sys" "$r_con" >> "${so_f%/*}/playlog.tsv" &&
      slog "play log: ${r_con} recovered (${r_secs} s, the session did not end normally)"
  done
}

run_retroarch() {  # core content logfile
  "${RETROARCH}" --appendconfig "${LPSX_RA_EXTRA}" ${LPSX_RA_ENTRYSLOT:+--entryslot "${LPSX_RA_ENTRYSLOT}"} \
    ${LPSX_RA_SHADER:+--set-shader "${LPSX_RA_SHADER}"} -L "$1" "$2" > "$3" 2>&1
}

# lpsx_resume_mark T0REF: after Save and exit, record the content in the profile's
# resume.tsv (one line per content, the newest wins). With a known state folder the
# slot's file must be newer than the launch, else the save did not happen.
lpsx_resume_mark() {
  [ -f /tmp/lpsx-save-exit ] || return 0
  rm -f /tmp/lpsx-save-exit
  rm_base=${L_CONTENT##*/}; rm_base=${rm_base%.*}
  if [ -n "$L_STATES" ] && [ -d "$L_STATES" ]; then
    found=$(find "$L_STATES" -name "${rm_base}.state${LPSX_RESUME_SLOT}" -newer "$1" 2>/dev/null | head -1)
    if [ -z "$found" ]; then slog "save and exit: no new ${rm_base}.state${LPSX_RESUME_SLOT} in ${L_STATES}, not marked"; return 0; fi
  fi
  rm_dir="${LPSX_HOME}/profiles/${L_PROFILE}"
  mkdir -p "$rm_dir" || return 0
  rm_con=$(printf '%s' "$L_CONTENT" | tr -d '\t\r\n')
  rm_tab=$(printf '\t')
  { [ -f "$rm_dir/resume.tsv" ] && grep -vF "${rm_con}${rm_tab}" "$rm_dir/resume.tsv"
    printf '%s\t%s\n' "$rm_con" "$(date +%s)"; } > "$rm_dir/resume.tsv.tmp" &&
    mv -f "$rm_dir/resume.tsv.tmp" "$rm_dir/resume.tsv"
  sync
  slog "save and exit: ${rm_con} (slot ${LPSX_RESUME_SLOT})"
}

# lpsx_native_saves: before LPSX's emulator runs a game, the save RAM RetroArch wrote for
# it. Both use <saves>/<content name>.srm in the same raw format (lpsx-nes writes fceumm's
# 8 KB of battery RAM, lpsx-snes snes9x's 1 KB << the header's size byte), so no conversion:
# the file is used as it is, and a copy is kept once in <saves>/retroarch-backup/ (never
# overwritten or removed). A save RetroArch sorted into a core folder (<saves>/<core
# name>/, sort_savefiles_enable) is copied up to <saves>/, where both read it; the original
# stays. Fails (the game then runs in RetroArch) when the backup cannot be written.
lpsx_native_saves() {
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

# Native games and homebrew open the ALSA default device. Give each launched
# process a private configuration with a conversion layer for its PCM format.
lpsx_app_audio() {
  lpsx_audio_dev
  if [ -n "${LPSX_AUDIO_DEV}" ]; then export AUDIODEV="${LPSX_AUDIO_DEV}"; else unset AUDIODEV; fi
  [ -n "${LPSX_AUDIO_BT}" ] || return 0
  app_audio_conf=$(mktemp /tmp/lpsx-app-alsa.XXXXXX) || { lpsx_app_audio_reset; return; }
  if ! printf 'pcm.!default {\n  type plug\n  slave.pcm "%s"\n}\n' "${LPSX_AUDIO_DEV}" > "$app_audio_conf"; then
    lpsx_app_audio_reset
    return
  fi
  export ALSA_CONFIG_PATH="${ALSA_CONFIG_PATH}:$app_audio_conf"
  export AUDIODEV=default SDL_AUDIO_ALSA_DEFAULT_DEVICE=default
  slog "audio: ALSA default -> ${LPSX_AUDIO_DEV}"
}
lpsx_app_audio_reset() {
  [ -z "$app_audio_conf" ] || rm -f "$app_audio_conf"
  unset app_audio_conf ALSA_CONFIG_PATH AUDIODEV SDL_AUDIO_ALSA_DEFAULT_DEVICE
  if [ -n "${LPSX_LD_BASE}" ]; then export LD_LIBRARY_PATH="${LPSX_LD_BASE}"; else unset LD_LIBRARY_PATH; fi
}
# lpsx_run_native: the game in lpsx-play with the system's engine; returns lpsx-play's
# exit code (3: no engine, 5: the engine refused the game; the reason is in
# logs/lpsx-play.log). Sets L_STATES to the native states folder.
lpsx_run_native() {
  lp_bin="${LPSX_HOME}/lpsx-play"
  lp_eng="${L_ENGINE:-${L_SYSTEM}}"
  # its states are not RetroArch's: a folder of their own (also what lpsx_resume_mark checks)
  L_STATES="${L_STATES:-${LPSX_HOME}/profiles/${L_PROFILE}/states}/native"
  mkdir -p "${L_STATES}"
  [ -n "${L_SAVES}" ] && mkdir -p "${L_SAVES}"
  chmod +x "${lp_bin}" 2>/dev/null
  [ -x "${lp_bin}" ] || { cp -f "${lp_bin}" /tmp/lpsx-play-bin && chmod +x /tmp/lpsx-play-bin && lp_bin=/tmp/lpsx-play-bin; }
  slog "native: ${L_CONTENT} (engine ${lp_eng}, profile ${L_PROFILE}, states ${L_STATES}${LPSX_RA_ENTRYSLOT:+, resume slot ${LPSX_RA_ENTRYSLOT}})"
  rm -f /tmp/lpsx-play.pid
  lpsx_app_audio
  SDL_VIDEODRIVER="${SDL_VIDEODRIVER:-wayland}" "${lp_bin}" --fullscreen \
    --engines "${LPSX_HOME}/engines" --core "${lp_eng}" --title "${L_TITLE}" \
    ${L_SAVES:+--save-dir "${L_SAVES}"} --state-dir "${L_STATES}" \
    --slot "${LPSX_RESUME_SLOT}" ${LPSX_RA_ENTRYSLOT:+--entryslot "${LPSX_RA_ENTRYSLOT}"} \
    --pidfile /tmp/lpsx-play.pid --controller-db "${LPSX_HOME}/gamecontrollerdb.txt" \
    ${L_CRT:+--option video_scanlines=on} \
    "${L_CONTENT}" > "${LOG}/lpsx-play.log" 2>&1
  lp_rc=$?
  lpsx_app_audio_reset
  slog "lpsx-play exit=${lp_rc}"
  [ "${lp_rc}" = 0 ] || slog "native: lpsx-play failed, see logs/lpsx-play.log"
  rm -f /tmp/lpsx-play.pid /tmp/lpsx-play-bin
  return "${lp_rc}"
}

# lpsx_run_app: a native homebrew program (kind=app), from its own folder. FAT32 sticks
# may not keep the exec bit: the program then runs from a copy in /tmp.
lpsx_run_app() {
  app_dir=${L_CONTENT%/*}; app_bin=${L_CONTENT}
  if [ ! -x "$app_bin" ]; then
    chmod +x "$app_bin" 2>/dev/null
    [ -x "$app_bin" ] || { cp -f "$app_bin" /tmp/lpsx-app-bin && chmod +x /tmp/lpsx-app-bin && app_bin=/tmp/lpsx-app-bin; }
  fi
  slog "app: ${L_CONTENT} (${L_TITLE:-?})"
  lpsx_app_audio
  ( cd "$app_dir" && LPSX_APP_DIR="$app_dir" SDL_VIDEODRIVER="${SDL_VIDEODRIVER:-wayland}" exec "$app_bin" ) \
    > "${LOG}/app.log" 2>&1 &
  app_pid=$!
  echo "$app_pid" > /tmp/lpsx-app.pid
  wait "$app_pid"
  slog "app exit=$?"
  lpsx_app_audio_reset
  rm -f /tmp/lpsx-app.pid /tmp/lpsx-app-bin
}
[ -f "${LPSX_HOME}/lpsx.conf" ] && . "${LPSX_HOME}/lpsx.conf"

( while true; do sleep 3; sync; done ) &
SYNCER=$!
echo "${SYNCER}" >> /tmp/lpsx-usb-writers.pids
echo "lpsx session $(date)" > "${LOG}/session.log"
# Kernel read-ahead of the stick: 2 MB instead of the default 128 KB. A game that streams
# from a disc image asks for it in small reads a second or two apart, and on a slow stick
# each of them takes ~200 ms (plus ~500 ms behind any small write): the emulation stopped
# ~300 ms every couple of seconds. With 2 MB the kernel reads ahead in long bursts, before
# the game needs the data. LPSX_MOUNTS / LPSX_SYS: for tests.
usb_readahead() {
  dev=$(awk -v h="${LPSX_HOME}/" '$2 != "/" && index(h, $2 "/") == 1 && length($2) > n { n = length($2); d = $1 }
        END { print d }' "${LPSX_MOUNTS:-/proc/mounts}" 2>/dev/null)
  blk=$(echo "${dev#/dev/}" | sed 's/[0-9]*$//')
  ra="${LPSX_SYS:-/sys}/block/${blk}/queue/read_ahead_kb"
  [ -n "${blk}" ] && [ -w "${ra}" ] || return 0
  [ "$(cat "${ra}")" -ge 2048 ] 2>/dev/null && return 0
  echo 2048 > "${ra}" && slog "usb: read-ahead of ${blk} set to 2048 kB"
}
usb_readahead
# profiles deleted in the frontend whose background removal did not finish
rm -rf "${LPSX_HOME}"/profiles/.trash-* 2>/dev/null
lpsx_session_recover

ARGS=""
# POWER (power.sh suspend) closes the game and the frontend and stops the compositor;
# /tmp/lpsx-suspending stays until power.sh resume has started it again
suspend_wait() {
  [ -f /tmp/lpsx-suspending ] || return 1
  slog "suspended: waiting for the resume"
  while [ -f /tmp/lpsx-suspending ]; do sleep 0.5; done
  # the stick did not come back: boot.sh restarts the console
  [ -f /tmp/lpsx-resume-failed ] && exit 3
  slog "resumed"
  return 0
}
while true; do
  suspend_wait
  rm -f /tmp/lpsx-launch
  # ARGS is a single word or empty (--attract / --focus-demo)
  # keep the previous frontend log (benchmarks run before a game would be lost)
  [ -s "${LOG}/lpsx.log" ] && mv -f "${LOG}/lpsx.log" "${LOG}/lpsx-prev.log"
  # The dashboard opens its own ALSA sink. Do not wait for Bluetooth here.
  lpsx_app_audio_reset
  SDL_VIDEODRIVER="${SDL_VIDEODRIVER:-wayland}" "${LPSX_HOME}/lpsx" \
    --home "${LPSX_HOME}" --log "${LOG}/lpsx.log" ${ARGS}
  rc=$?
  ARGS=""
  slog "lpsx exit=${rc}"
  # RESET in the dashboard (lpsx-buttons): start the frontend again
  if [ -f /tmp/lpsx-restart ]; then rm -f /tmp/lpsx-restart; slog "dashboard restarted (RESET)"; continue; fi
  case "${rc}" in
    10|11) ;;
    *)
      suspend_wait && continue
      if [ -n "${LPSX_COMPOSITOR}" ] && [ "${rc}" != 12 ] && [ "${rc}" != 13 ] && [ "${rc}" != 14 ] && [ "${rc}" != 16 ] &&
         { ! pidof weston >/dev/null || [ ! -S "${XDG_RUNTIME_DIR}/wayland-0" ]; }; then
        rc=15
      fi
      break ;;
  esac
  lpsx_parse_launch /tmp/lpsx-launch || { slog "launch request missing or invalid"; break; }
  # the exit code wins over the file
  if [ "${rc}" = "11" ]; then L_MODE=demo; else L_MODE=normal; fi
  L_OPT_FILE=""
  if [ -n "${L_OPT_CORE_NAME}" ]; then
    lpsx_merge_opt "${LPSX_CORE_OPT_DIR}/${L_OPT_CORE_NAME}/${L_OPT_CORE_NAME}.opt" /tmp/lpsx-opt.kv ||
      slog "core options merge failed for ${L_OPT_CORE_NAME}"
    # game_specific_options: a <core>/<content name>.opt takes precedence over the preset
    gso=${L_CONTENT##*/}; gso="${LPSX_CORE_OPT_DIR}/${L_OPT_CORE_NAME}/${gso%.*}.opt"
    [ -n "${LPSX_CORE_OPT_DIR}" ] && [ -f "${gso}" ] &&
      slog "warning: ${gso} exists and overrides the graphics preset for this game"
  fi
  if [ "${L_MODE}" = demo ]; then
    lpsx_run_demo
    continue
  fi
  lpsx_profile_dirs
  if [ "${L_KIND}" = app ]; then
    t0=$(date +%s)
    lpsx_session_open "$t0"
    lpsx_run_app
    lpsx_session_close
    lpsx_playlog "$t0"
    continue
  fi
  LPSX_RA_ENTRYSLOT=""
  [ "${L_RESUME}" = 1 ] && LPSX_RA_ENTRYSLOT=${LPSX_RESUME_SLOT}
  export LPSX_RA_ENTRYSLOT
  if [ "${L_RUNNER}" = native ]; then
    # nat_why: why RetroArch runs the game instead (empty: lpsx-play ran it)
    nat_why=""
    case "${L_CONTENT##*.}" in [Zz][Ii][Pp]|7[Zz]) nat_why="lpsx-play does not open .${L_CONTENT##*.} archives" ;; esac
    [ -z "${nat_why}" ] && { lpsx_native_saves || nat_why="its save RAM could not be backed up"; }
    if [ -z "${nat_why}" ]; then
      nat_states=${L_STATES}
      rm -f /tmp/lpsx-save-exit; : > /tmp/lpsx-t0
      t0=$(date +%s)
      lpsx_session_open "$t0"
      lpsx_run_native
      nat_rc=$?
      lpsx_session_close
      case "${nat_rc}" in
        3) nat_why="no engine lpsx-${L_ENGINE:-${L_SYSTEM}}.so" ;;
        5) nat_why="LPSX's emulator cannot run it yet" ;;
        126|127) nat_why="lpsx-play cannot be started" ;;
      esac
      if [ -z "${nat_why}" ]; then
        lpsx_resume_mark /tmp/lpsx-t0
        lpsx_playlog "$t0"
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
  lpsx_build_ra_extra
  # the game's cover for RetroArch's quick menu (Ozone's LPSX theme reads it)
  LPSX_RA_COVER=""
  [ -n "${L_COVER}" ] && [ -f "${L_COVER}" ] && LPSX_RA_COVER=${L_COVER}
  export LPSX_RA_COVER
  rm -f /tmp/lpsx-save-exit; : > /tmp/lpsx-t0
  slog "launch: ${L_CONTENT} (system ${L_SYSTEM:-?}, profile ${L_PROFILE}, saves ${L_SAVES:-default}, graphics ${L_GRAPHICS:-default}${L_CRT:+, crt ${L_CRT}}${L_OPT_FILE:+, options ${L_OPT_FILE}}${LPSX_RA_ENTRYSLOT:+, resume slot ${LPSX_RA_ENTRYSLOT}})"
  # a truncated copy is the usual reason a game never starts: keep its size in the log
  slog "content: $(wc -c < "${L_CONTENT}" 2>/dev/null || echo '?') bytes"
  t0=$(date +%s)
  lpsx_discs
  lpsx_session_open "$t0"
  run_retroarch "${L_CORE}" "${RA_CONTENT}" "${LOG}/retroarch.log"
  slog "retroarch exit=$?"
  lpsx_session_close
  lpsx_resume_mark /tmp/lpsx-t0
  lpsx_playlog "$t0"
done

kill "${SYNCER}" 2>/dev/null
case "${rc}" in 14|15) exit "${rc}" ;; esac  # mode preview or lost Wayland display
sync
# 12: the frontend asked for a restart (Display settings); boot.sh restarts the console
# 13: "Restart and update" (Settings > System): boot.sh installs the staged update first
[ "${rc}" = 12 ] && exit 12
[ "${rc}" = 13 ] && exit 13
[ "${rc}" = 16 ] && exit 16  # Power off: return to Sony standby without an RTC wake
exit 0
