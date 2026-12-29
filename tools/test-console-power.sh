#!/bin/sh
# Exercise the actual boot.sh exit dispatch and reboot functions in an isolated
# BusyBox container. No devices, system manager or host power controls are mounted.
set -eu
ROOT=$(cd "$(dirname "$0")/.." && pwd)
docker run --rm --network none -i -v "$ROOT/scripts/boot.sh:/boot.sh:ro" -v "$ROOT/scripts/run.sh:/run.sh:ro" busybox:latest sh <<'TEST'
set -eu
trap 'if [ "$?" != 0 ]; then cat /calls; fi' EXIT
mkdir -p /data/power /ram /rtc
echo 1000 > /rtc/since_epoch
sed -n '/^# 12: the frontend/,$p' /run.sh > /propagate
for code in 12 13 16; do
  result=0
  rc=$code sh /propagate || result=$?
  [ "$result" = "$code" ]
done
sed -n '/^reboot_log() {/,/^# SOFTWARE UPDATE/p' /boot.sh | sed 's|/sys/class/rtc/rtc0|/rtc|g' > /functions
sed -n '/^if .*lpsx-resume-failed.*then$/,/^# 3\. stock Sony menu/p' /boot.sh > /dispatch
cat >> /dispatch <<'END'
echo stock
END
cat > /ram/logsync.sh <<'END'
echo flush >> /calls
END
hook=/run/systemd/system/systemd-reboot.service.d/90-lpsx-wake.conf
run_case() {
  rm -f "$hook"
  scenario=$2
  : > /calls
  : > /data/power/control
  : > /rtc/wakealarm
  case "$2" in
    busy) echo 1500 > /rtc/wakealarm ;;
    absent) rm /rtc/wakealarm ;;
  esac
  rm -f /tmp/lpsx-resume-failed
  (
    set +eu
    SESSION_RC=$1
    LPSX_RAM=1
    RUN=/ram
    LPSX_WESTON=42
    case "$2" in
      early) unset LPSX_WESTON ;;
      missing) touch /tmp/lpsx-resume-failed ;;
    esac
    status=$3
    # The RTC translates a relative write into an absolute timestamp.
    cat() {
      if [ "$1" = /rtc/wakealarm ] && grep -qx '+10' /rtc/wakealarm; then
        echo 1010 > /rtc/wakealarm
      fi
      command cat "$@"
    }
    probes=0
    BUTTONS_PID=777
    kill() {
      [ "$1" = -0 ] || return 0
      probes=$((probes + 1))
      [ "$scenario" = stuck ] || [ "$probes" -le 2 ]
    }
    systemctl() {
      echo "systemctl $*" >> /calls
      case "$1" in
        daemon-reload) return 0 ;;
        --no-pager) [ "$scenario" != direct ] && cat "$hook"; return ;;
      esac
      if [ "$status" = 0 ] && [ -f "$hook" ]; then
        echo "before=$(cat /rtc/wakealarm)" >> /calls
        if [ "$scenario" = race ]; then echo 1500 > /rtc/wakealarm; fi
        sh -c "$(sed -n 's/^ExecStartPre=-//p' "$hook")"
      fi
      echo "alarm=$(cat /rtc/wakealarm 2>/dev/null)" >> /calls
      echo "test result"
      return "$status"
    }
    sync() { echo sync >> /calls; }
    sleep() { echo "sleep $1" >> /calls; if [ "$1" = 60 ]; then exit 0; fi; }
    pw_stop_weston() { echo weston >> /calls; }
    update_install() { echo update >> /calls; }
    . /functions
    if [ "$2" = early ]; then unset -f pw_stop_weston; console_reboot; fi
    . /dispatch
  ) >> /calls 2>&1
  if [ "$2" = stock ]; then
    grep -qx stock /calls
    ! grep -q systemctl /calls || exit 1
    return
  fi
  [ "$(grep -cx 'systemctl --no-block reboot' /calls)" = 1 ]
  ! grep -qx 'sleep 3' /calls || exit 1
  if [ "$2" = stuck ]; then
    [ "$(grep -cx 'sleep 0.1' /calls)" = 30 ]
    grep -q 'worker timeout' /calls
  else
    [ "$(grep -cx 'sleep 0.1' /calls)" = 2 ]
  fi
  grep -qx flush /calls
  case "$2" in
    off) grep -qx 'alarm=' /calls; grep -q 'power off requested' /calls ;;
    busy|race) grep -qx 'alarm=1500' /calls; [ "$(cat /rtc/wakealarm)" = 1500 ] ;;
    absent) grep -q 'RTC unavailable' /calls ;;
    direct) grep -qx 'alarm=1010' /calls; grep -q 'RTC wake armed' /calls; [ ! -f "$hook" ] ;;
    *) grep -q 'RTC wake scheduled' /calls
       if [ "$3" = 0 ]; then
         grep -qx 'before=' /calls
         grep -qx 'alarm=1010' /calls
       else
         [ ! -f "$hook" ] && [ ! -s /rtc/wakealarm ] || exit 1
       fi ;;
  esac
  if [ "$2" != early ]; then
    [ "$(grep -n '^weston$' /calls | cut -d: -f1)" -lt "$(grep -n '^systemctl --no-block' /calls | cut -d: -f1)" ]
  fi
  if [ "$1" = 13 ]; then grep -qx update /calls; fi
  if [ "$3" = 0 ]; then
    grep -qx 'reboot: systemd accepted request' /calls
    [ ! -s /data/power/control ]
  else
    grep -qx 'reboot: systemctl returned 1: test result' /calls
    [ "$(cat /data/power/control)" = reboot ]
    if [ "$2" = direct ]; then [ "$(cat /rtc/wakealarm)" = 0 ]; fi
  fi
}
run_case 12 restart 0
run_case 12 restart 1
run_case 13 update 0
run_case 0 early 0
run_case 0 missing 0
run_case 0 stock 0
run_case 16 off 0
run_case 12 busy 0
run_case 12 busy 1
run_case 12 absent 0
run_case 12 race 0
run_case 12 direct 0
run_case 12 direct 1
run_case 12 stuck 0
echo '14 console power scenarios and 3 session exit codes passed'
TEST
