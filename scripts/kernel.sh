#!/bin/sh
# The console's kernel: see which one runs, put Sony's stock kernel back in BOOTIMG1 (or the
# one that was there before), or install the rear-boot patch. The ONLY part of LPSX that
# writes to the console's internal memory, and only when the user confirms it in Settings.
#
#   kernel.sh status         kernel=<stock|lpsxotg|eris47|mmc2019|other> boot1=<md5>
#                            boot2=<stock|bad> backup=<newest backup file or none>
#                            patch=<installed|ready|none> uname=<uname -v>
#                            misc=<a|b|trial|unknown> (the boot loader's slot flags, below)
#                            recovery=<ready|none> (the firmware backup on the stick holds Sony's BOOTIMG2)
#   kernel.sh restore-stock  back up BOOTIMG1 to the stick, then BOOTIMG2 (Sony's, kept
#                            intact by every console for recovery) -> BOOTIMG1
#   kernel.sh restore-backup <file>   write a backup made by restore-stock back to BOOTIMG1
#   kernel.sh patch          the rear-boot patch: <home>/kernel/BOOTIMG1-lpsx-otg.img ->
#                            BOOTIMG1, same steps and checks as restore-stock. That image is
#                            Sony's kernel plus psc-platform's psc_boot_host (the rear
#                            micro-USB port is a USB host from boot, so the console boots a
#                            stick on a powered OTG adapter there); only the build whose md5
#                            is PATCH_MD5 is written. Undone by restore-stock.
#   kernel.sh apply-patches <ids>
#                            "rear-boot" installs rear boot with the USB suspend correction.
#                            "none" restores stock. Older combined identifiers remain aliases.
#                            Unknown profiles and missing images fail before any write.
#   kernel.sh firmware-backup  read-only copy of the system partitions to the stick
#                              (<home>/backup/firmware: BOOTIMG1/2, SEC_RO, MISC, TEE1/2,
#                              ROOTFS1/2, USRDATA, mmcblk0boot0/1 + MANIFEST; ~590 MB,
#                              about 3 minutes). Done once: restore-* run it first when
#                              there is none. GAADATA (Sony's 15 GB of games) is left out.
#   kernel.sh trial <image>  start a test kernel once, for kernel development: <image> (any
#                            8 MiB FIT kernel partition, ARM32 or ARM64) -> BOOTIMG2, then
#                            the boot loader's one-time flag for BOOTIMG2 in MISC. The next
#                            restart starts it; the restart after that, or a power cycle
#                            after a hang, is back on BOOTIMG1, which this never writes.
#                            Needs Sony's BOOTIMG2 in the firmware backup (taken first).
#   kernel.sh trial-end      MISC back to BOOTIMG1, then Sony's kernel back in BOOTIMG2
#                            from the firmware backup. While BOOTIMG2 holds a test kernel
#                            the commands above refuse (boot2) and Settings offers no write.
#
# MISC starts with four little-endian words that the boot loader reads before it picks a
# kernel: the last good slot (0 = BOOTIMG1), start BOOTIMG1 once (2), start BOOTIMG2 once
# (2), and the slot it started last. With the last good slot 0 and the BOOTIMG2 word 2 it
# starts BOOTIMG2 and writes "0, -1, -1, 1"; on the next start it is back on BOOTIMG1.
# status misc=: a (BOOTIMG1), b (the last start was the one-time BOOTIMG2), trial (armed).
#
# Progress on stdout, one line per step: "step backup|write|verify" ("backup <file>" once the
# copy is verified), then "ok <file>" or
# "error <code>" (and exit 1). Codes: boot2 (BOOTIMG2 is not Sony's), same (nothing to do),
# space, backup (the copy on the stick did not verify), image (a backup file is not a
# kernel partition), write (written but did not verify: the backup was written back and
# verified), revert (that write-back failed too: the console needs the recovery path),
# misc (MISC holds flags this script does not know, or did not verify: nothing is armed).
# trial and trial-end report "step firmware|write|flag" and end with "ok trial <md5>" or
# "ok". A trial write that does not verify leaves MISC on BOOTIMG1.
#
# Gates, in order, before anything is written:
#   - BOOTIMG2 is byte for byte Sony's stock kernel partition (md5 28ce5f…)
#   - patch: the image is the known build (PATCH_MD5) and looks like a kernel partition
#   - BOOTIMG1 differs from what is about to be written
#   - BOOTIMG1 copied to <home>/backup/kernel/BOOTIMG1-<md5>.img on the stick, synced, read
#     back and compared (an existing copy with that name is checked, never overwritten)
# Write: dd conv=fsync of the whole 8 MiB partition, then read back and compare. On a
# mismatch the backup is written back the same way at once and verified.
# The window where a power cut leaves no bootable BOOTIMG1 is the write itself (8 MiB, well
# under a second on the eMMC). Then the console needs the external recovery path with the
# backup above, which is why it is copied first and kept.
# Tests: KERNEL_BOOT1 / KERNEL_BOOT2 point at files instead of the partitions,
# KERNEL_STOCK_MD5 replaces Sony's md5, KERNEL_PATCH_MD5 the patch's, KERNEL_FAULT=write|revert|backup inject a failure.
# KERNEL_MISC points at a file for MISC; KERNEL_FAULT=trial-write|misc fails those writes.
LPSX_HOME="${LPSX_HOME:-/media/lpsx}"
BOOT1="${KERNEL_BOOT1:-/dev/disk/by-partlabel/BOOTIMG1}"
BOOT2="${KERNEL_BOOT2:-/dev/disk/by-partlabel/BOOTIMG2}"
STOCK_MD5="${KERNEL_STOCK_MD5:-28ce5f6de4981764411393310311b517}"
# psc-platform kernel/build-otg-kernel.sh (out/kernel-otg/BOOTIMG1-lpsx-otg.img.md5)
PATCH_MD5="${KERNEL_PATCH_MD5:-2eaa53c2a77185e32c860fed2dbe0f77}"
PATCH_IMG="${KERNEL_PATCH_IMG:-${LPSX_HOME}/kernel/BOOTIMG1-lpsx-otg.img}"
# Older builds are only recognized as installed versions, never as install sources.
LEGACY_PATCH_MD5="${KERNEL_LEGACY_PATCH_MD5:-421d4908595c21577e3d4a6e3ca4f357}"
SIZE=8388608
BK="${LPSX_HOME}/backup/kernel"
FW="${LPSX_HOME}/backup/firmware"
PARTS="${KERNEL_PARTDIR:-/dev/disk/by-partlabel}"      # tests: a folder of files
MMC="${KERNEL_MMCDIR:-/dev}"                            # mmcblk0boot0/1
MISC="${KERNEL_MISC:-${PARTS}/MISC}"
# MISC's first 16 bytes as hex, and the octal printf strings that write them
MISC_A=00000000ffffffffffffffff00000000
MISC_B=00000000ffffffffffffffff01000000
MISC_TRIAL=00000000ffffffff0200000000000000
MISC_A_BYTES='\000\000\000\000\377\377\377\377\377\377\377\377\000\000\000\000'
MISC_TRIAL_BYTES='\000\000\000\000\377\377\377\377\002\000\000\000\000\000\000\000'
LOGF="${LPSX_HOME}/logs/kernel-restore.log"   # logs/kernel.log is the boot's dmesg
STOCK_UNAME="#1 SMP PREEMPT Sun Sep 9 15:21:14 UTC 2018"
ERIS47_UNAME="#1 SMP PREEMPT Sun Feb 23 19:09:17 UTC 2020"
MMC2019_UNAME="#1 SMP PREEMPT Fri Aug 16 08:38:35 UTC 2019"

mkdir -p "$(dirname "${LOGF}")" 2>/dev/null || LOGF=/dev/null   # every dd logs its errors here
log() { echo "$(date -u '+%F %T') $*" >> "${LOGF}" 2>/dev/null; }
fail() { log "error $1: $2"; echo "error $1"; exit 1; }
md5_of() { [ -f "$1" ] && md5sum < "$1" 2>/dev/null | cut -d' ' -f1; }
# the first SIZE bytes (a partition reads as exactly that; a file may be shorter)
md5_part() { dd if="$1" bs=4096 count=$((SIZE / 4096)) 2>/dev/null | md5sum | cut -d' ' -f1; }

kernel_name() {
  case "$(uname -v)" in
    "${STOCK_UNAME}")   # the patch answers uname -v like Sony's; /proc/version tells it apart
      if grep -qE '(lpsx|lumen)@psc-platform' "${KERNEL_PROC_VERSION:-/proc/version}" 2>/dev/null; then echo lpsxotg; else echo stock; fi ;; "${ERIS47_UNAME}") echo eris47 ;;
    "${MMC2019_UNAME}") echo mmc2019 ;; *) echo other ;;
  esac
}

# write a SIZE-byte image to BOOTIMG1 and check it; $1 image, $2 its md5
write_verify() {
  dd if="$1" of="${BOOT1}" bs=4096 count=$((SIZE / 4096)) conv=fsync,notrunc 2>>"${LOGF}" || return 1
  sync
  [ "${KERNEL_FAULT}" = write ] && { printf 'X' | dd of="${BOOT1}" bs=1 seek=100 conv=notrunc 2>/dev/null; KERNEL_FAULT=; }
  [ "${KERNEL_FAULT}" = revert ] && printf 'Y' | dd of="${BOOT1}" bs=1 seek=200 conv=notrunc 2>/dev/null   # both writes
  [ "$(md5_part "${BOOT1}")" = "$2" ]
}

# copy BOOTIMG1 to the stick and verify the copy; prints its path
backup_boot1() {
  m=$(md5_part "${BOOT1}"); f="${BK}/BOOTIMG1-${m}.img"
  mkdir -p "${BK}" || return 1
  if [ -f "${f}" ] && [ "$(md5_of "${f}")" = "${m}" ]; then echo "${f}"; return 0; fi   # already there and good
  [ -f "${f}" ] && f="${BK}/BOOTIMG1-${m}-$(date +%s).img"   # never overwrite a file
  dd if="${BOOT1}" of="${f}.part" bs=4096 count=$((SIZE / 4096)) 2>>"${LOGF}" || return 1
  sync
  [ "${KERNEL_FAULT}" = backup ] && printf 'Z' | dd of="${f}.part" bs=1 seek=300 conv=notrunc 2>/dev/null
  [ "$(md5_of "${f}.part")" = "${m}" ] || { rm -f "${f}.part"; return 1; }
  mv "${f}.part" "${f}" && echo "${m}  $(basename "${f}")" > "${f}.md5" && sync && echo "${f}"
}

# the image must look like a kernel partition: SIZE bytes and the FIT magic d00dfeed
check_image() {
  [ "$(stat -c %s "$1" 2>/dev/null)" = "${SIZE}" ] || return 1
  [ "$(dd if="$1" bs=4 count=1 2>/dev/null | od -An -tx1 | tr -d ' \n')" = d00dfeed ]
}

misc_words() { dd if="${MISC}" bs=16 count=1 2>/dev/null | od -An -tx1 | tr -d ' \n'; }
misc_state() {
  case "$(misc_words)" in
    "${MISC_A}") echo a ;; "${MISC_B}") echo b ;; "${MISC_TRIAL}") echo trial ;; *) echo unknown ;;
  esac
}
# write MISC's first 16 bytes and read them back; $1 printf string, $2 expected hex
misc_set() {
  printf "$1" | dd of="${MISC}" bs=16 count=1 conv=notrunc,fsync 2>>"${LOGF}" || return 1
  sync
  [ "${KERNEL_FAULT}" = misc ] && [ "$2" = "${MISC_TRIAL}" ] && printf 'M' | dd of="${MISC}" bs=1 seek=8 conv=notrunc 2>/dev/null
  [ "$(misc_words)" = "$2" ]
}

# write a SIZE-byte image to BOOTIMG2 and check it; $1 image, $2 its md5
write_boot2() {
  dd if="$1" of="${BOOT2}" bs=4096 count=$((SIZE / 4096)) conv=fsync,notrunc 2>>"${LOGF}" || return 1
  sync
  [ "${KERNEL_FAULT}" = trial-write ] && printf 'T' | dd of="${BOOT2}" bs=1 seek=100 conv=notrunc 2>/dev/null
  [ "$(md5_part "${BOOT2}")" = "$2" ]
}

# read-only: every partition read twice, the two md5 compared, then listed in MANIFEST.
# A complete MANIFEST already there: nothing to do (it is never overwritten).
firmware_backup() {
  [ -f "${FW}/MANIFEST" ] && { echo "firmware ${FW}"; return 0; }
  avail=$(df -k "${LPSX_HOME}" 2>/dev/null | awk 'NR == 2 {print $4}')
  [ -n "${avail}" ] && [ "${avail}" -lt 700000 ] && fail space "${avail} KiB free, the firmware copy needs about 600 MB"
  mkdir -p "${FW}" || fail backup "cannot create ${FW}"
  sync
  : > "${FW}/MANIFEST.part"
  for p in BOOTIMG1 BOOTIMG2 SEC_RO MISC TEE1 TEE2 ROOTFS1 ROOTFS2 USRDATA mmcblk0boot0 mmcblk0boot1; do
    case "$p" in mmcblk0boot*) dev="${MMC}/$p" ;; *) dev="${PARTS}/$p" ;; esac
    [ -e "${dev}" ] || { log "firmware: no ${dev}, skipped"; continue; }
    echo "fw ${p}"
    dd if="${dev}" of="${FW}/${p}.img.part" bs=65536 2>>"${LOGF}" || { rm -f "${FW}/${p}.img.part"; fail backup "reading ${p}"; }
    sync
    m1=$(md5_of "${FW}/${p}.img.part"); m2=$(md5sum < "${dev}" | cut -d' ' -f1)
    [ "${KERNEL_FAULT}" = firmware ] && [ "$p" = ROOTFS1 ] && m2=0
    [ -n "${m1}" ] && [ "${m1}" = "${m2}" ] || { rm -f "${FW}/${p}.img.part"; fail backup "${p}: the copy does not match a second read"; }
    mv "${FW}/${p}.img.part" "${FW}/${p}.img"
    echo "${m1}  $(stat -c %s "${FW}/${p}.img")  ${p}.img" >> "${FW}/MANIFEST.part"
  done
  { echo "# $(date -u '+%F %T') UTC, kernel $(uname -v)"; cat "${FW}/MANIFEST.part"; } > "${FW}/MANIFEST" && rm -f "${FW}/MANIFEST.part" && sync
  log "firmware backup in ${FW}: $(grep -c img "${FW}/MANIFEST") partitions"
  echo "firmware ${FW}"
}

install_image() {  # image md5 what
  img=$1; want=$2
  # POWER waits while this exists (power.sh suspend); gone however this script ends
  : > /tmp/lpsx-kernel-writing; trap 'rm -f /tmp/lpsx-kernel-writing' EXIT INT TERM
  [ "$(md5_part "${BOOT1}")" = "${want}" ] && fail same "BOOTIMG1 already is ${3}"
  avail=$(df -k "${LPSX_HOME}" 2>/dev/null | awk 'NR == 2 {print $4}')
  [ -n "${avail}" ] && [ "${avail}" -lt 20480 ] && fail space "${avail} KiB free on the stick"
  echo "step firmware"
  firmware_backup || exit 1
  echo "step backup"
  bk=$(backup_boot1) || fail backup "the copy of BOOTIMG1 did not verify"
  log "backup ${bk} ($(md5_of "${bk}"))"
  echo "backup ${bk}"   # reported at once: if anything after fails, this file saves the console
  echo "step write"
  log "writing ${3} (${want}) to BOOTIMG1"
  if write_verify "${img}" "${want}"; then
    echo "step verify"; log "BOOTIMG1 = ${want}, verified"; echo "ok ${bk}"; return 0
  fi
  log "BOOTIMG1 did not verify after the write: writing the backup back"
  if write_verify "${bk}" "$(md5_of "${bk}")"; then fail write "write did not verify; the previous kernel was written back and verified"; fi
  fail revert "write did not verify and the write-back failed too: use the recovery path with ${bk}"
}

# Patch versions are independent of LPSX releases. Entries are ordered by
# revision, including the pre-release images. Keep old hashes for upgrades.
patch_revision() {
  case "$1" in
    "${LEGACY_PATCH_MD5}") echo 1 ;;
    4f7653ebdc09234c59183c706191f4d2) echo 2 ;;
    bc67bb0771630ec1361cef1d304a79b3) echo 3 ;;
    4eebeaaae9c3d2227ca43e60eadbeb30) echo 4 ;;
    9778194c7fe288a12be3d7bce059e25d) echo 5 ;;
    "${PATCH_MD5}") echo 6 ;;
    *) echo 0 ;;
  esac
}
patch_version() {
  case "$1" in
    1) echo v1 ;;
    2|3|4|5) echo "v2-rc$(( $1 - 1 ))" ;;
    6) echo v2 ;;
    *) echo none ;;
  esac
}
target_rev=$(patch_revision "${PATCH_MD5}")

case "$1" in
  status)
    b2=bad; [ -e "${BOOT2}" ] && [ "$(md5_part "${BOOT2}")" = "${STOCK_MD5}" ] && b2=stock
    last=$(ls -t "${BK}"/BOOTIMG1-*.img 2>/dev/null | head -1)
    b1=$(md5_part "${BOOT1}" 2>/dev/null)
    echo "kernel=$(kernel_name)"; echo "boot1=${b1}"; echo "boot2=${b2}"
    echo "backup=${last:-none}"
    current_rev=$(patch_revision "${b1}")
    p=none; patches=""; available=none
    [ "${current_rev}" -gt 0 ] && patches=rear-boot
    if [ "${b1}" = "${PATCH_MD5}" ]; then
      p=installed
    elif [ "${current_rev}" -lt "${target_rev}" ] && [ "$(md5_of "${PATCH_IMG}")" = "${PATCH_MD5}" ]; then
      p=ready; available=$(patch_version "${target_rev}")
    fi
    echo "patch=${p}"; echo "patches=${patches}"
    echo "patch_version=$(patch_version "${current_rev}")"
    echo "patch_available=${available}"
    echo "uname=$(uname -v)"; echo "misc=$(misc_state)"
    r=none; [ "$(md5_of "${FW}/BOOTIMG2.img")" = "${STOCK_MD5}" ] && r=ready
    echo "recovery=${r}" ;;
  patch)
    exec sh "$0" apply-patches rear-boot ;;
  apply-patches)
    ids="${2:-}"
    case "${ids}" in
      none) exec sh "$0" restore-stock ;;
      rear-boot|rear-boot,usb-suspend|usb-suspend,rear-boot) img="${PATCH_IMG}"; want="${PATCH_MD5}" ;;
      *) fail image "no kernel image for patches: ${ids}" ;;
    esac
    [ "$(id -u)" = 0 ] || fail root "not root"
    [ "$(md5_part "${BOOT2}")" = "${STOCK_MD5}" ] || fail boot2 "BOOTIMG2 is not Sony's stock kernel partition"
    # Require the same version the Settings card showed, even after a USB swap.
    [ -z "${3:-}" ] || [ "$3" = "$(patch_version "${target_rev}")" ] || fail image "patch version changed"
    current_rev=$(patch_revision "$(md5_part "${BOOT1}")")
    [ "${current_rev}" -le "${target_rev}" ] || fail image "refusing a patch downgrade"
    [ -f "${img}" ] || fail image "no ${img}"
    check_image "${img}" || fail image "${img} is not a kernel partition image"
    tmp=/tmp/lpsx-patch.img
    cp "${img}" "${tmp}" && [ "$(md5_of "${tmp}")" = "${want}" ] ||
      { rm -f "${tmp}"; fail image "${img} is not the known kernel build (${want})"; }
    install_image "${tmp}" "${want}" "the kernel patches (${ids})"; rc=$?
    rm -f "${tmp}"; exit ${rc} ;;
  restore-stock)
    [ "$(id -u)" = 0 ] || fail root "not root"
    [ "$(md5_part "${BOOT2}")" = "${STOCK_MD5}" ] || fail boot2 "BOOTIMG2 is not Sony's stock kernel partition"
    # from a RAM copy: the partition is not read twice while it is written elsewhere
    tmp=/tmp/lpsx-bootimg2.img
    dd if="${BOOT2}" of="${tmp}" bs=4096 count=$((SIZE / 4096)) 2>>"${LOGF}" && [ "$(md5_of "${tmp}")" = "${STOCK_MD5}" ] ||
      { rm -f "${tmp}"; fail boot2 "BOOTIMG2 did not read back as Sony's"; }
    install_image "${tmp}" "${STOCK_MD5}" "Sony's stock kernel"; rc=$?
    rm -f "${tmp}"; exit ${rc} ;;
  firmware-backup)
    [ "$(id -u)" = 0 ] || fail root "not root"
    firmware_backup ;;
  restore-backup)
    [ "$(id -u)" = 0 ] || fail root "not root"
    f=$2; [ -f "${f}" ] || fail image "no such backup ${f}"
    check_image "${f}" || fail image "${f} is not a kernel partition image"
    m=$(md5_of "${f}")
    [ -f "${f}.md5" ] && [ "$(cut -d' ' -f1 "${f}.md5")" != "${m}" ] && fail image "${f} does not match its .md5"
    install_image "${f}" "${m}" "the backup $(basename "${f}")" ;;
  trial)
    [ "$(id -u)" = 0 ] || fail root "not root"
    f=$2; [ -f "${f}" ] || fail image "no such image ${f}"
    check_image "${f}" || fail image "${f} is not a kernel partition image"
    st=$(misc_state); [ "${st}" = unknown ] && fail misc "MISC starts with $(misc_words), not a state this script knows"
    : > /tmp/lpsx-kernel-writing; trap 'rm -f /tmp/lpsx-kernel-writing' EXIT INT TERM
    # from a RAM copy, checked there: what is written is what was checked
    tmp=/tmp/lpsx-trial.img
    cp "${f}" "${tmp}" || { rm -f "${tmp}"; fail space "no room in /tmp for ${f}"; }
    m=$(md5_of "${tmp}")
    [ "${m}" = "${STOCK_MD5}" ] && { rm -f "${tmp}"; fail image "that is Sony's kernel: use trial-end"; }
    echo "step firmware"
    firmware_backup || { rm -f "${tmp}"; exit 1; }
    # the way back for BOOTIMG2: Sony's partition, verified, in the firmware backup
    [ "$(md5_of "${FW}/BOOTIMG2.img")" = "${STOCK_MD5}" ] ||
      { rm -f "${tmp}"; fail boot2 "${FW}/BOOTIMG2.img is not Sony's stock kernel partition"; }
    echo "step write"
    log "trial: writing ${f} (${m}) to BOOTIMG2"
    if [ "$(md5_part "${BOOT2}")" != "${m}" ] && ! write_boot2 "${tmp}" "${m}"; then
      rm -f "${tmp}"
      [ "${st}" = trial ] && misc_set "${MISC_A_BYTES}" "${MISC_A}"
      fail write "BOOTIMG2 did not verify; the boot loader stays on BOOTIMG1"
    fi
    rm -f "${tmp}"
    echo "step flag"
    misc_set "${MISC_TRIAL_BYTES}" "${MISC_TRIAL}" || {
      misc_set "${MISC_A_BYTES}" "${MISC_A}"
      fail misc "MISC did not verify; written back to BOOTIMG1: $(misc_words)"; }
    log "trial: BOOTIMG2 = ${m}, starts once at the next restart"
    echo "ok trial ${m}" ;;
  trial-end)
    [ "$(id -u)" = 0 ] || fail root "not root"
    fw="${FW}/BOOTIMG2.img"
    [ "$(md5_of "${fw}")" = "${STOCK_MD5}" ] || fail boot2 "${fw} is not Sony's stock kernel partition"
    st=$(misc_state); [ "${st}" = unknown ] && fail misc "MISC starts with $(misc_words), not a state this script knows"
    : > /tmp/lpsx-kernel-writing; trap 'rm -f /tmp/lpsx-kernel-writing' EXIT INT TERM
    echo "step flag"
    [ "${st}" = a ] || misc_set "${MISC_A_BYTES}" "${MISC_A}" || fail misc "MISC did not verify: $(misc_words)"
    echo "step write"
    if [ "$(md5_part "${BOOT2}")" != "${STOCK_MD5}" ]; then
      tmp=/tmp/lpsx-bootimg2.img
      cp "${fw}" "${tmp}" && [ "$(md5_of "${tmp}")" = "${STOCK_MD5}" ] ||
        { rm -f "${tmp}"; fail space "could not copy ${fw} to /tmp"; }
      write_boot2 "${tmp}" "${STOCK_MD5}"; rc=$?
      rm -f "${tmp}"
      [ ${rc} = 0 ] || fail write "BOOTIMG2 did not verify; MISC is on BOOTIMG1, run trial-end again"
    fi
    log "trial-end: BOOTIMG2 = Sony's, MISC on BOOTIMG1"
    echo "ok" ;;
  *) sed -n '2,38p' "$0" | sed 's/^# \{0,1\}//'; exit 2 ;;
esac
