#!/bin/sh
# Offline test of scripts/kernel.sh on the console's own userland (ROOTFS1 under ARMv7
# emulation, docker image psc-rootfs:dump), with files standing in for the partitions:
#   BOOTIMG2  Sony's stock boot.img (from a LRECOVERY.EPB backup: md5 28ce5f…)
#   BOOTIMG1  Project Eris v47's kernel image, padded to 8 MiB
#   the rear-boot patch: Sony's image with one byte changed (kernel.sh only checks its md5)
#   tools/test-kernel.sh <LRECOVERY.EPB> <project_eris_kernel_v47.img>
# KERNEL_TEST_TMP: parent for the temporary work folder (default: system temp).
set -e
EPB=$1; ERIS=$2
[ -f "$EPB" ] && [ -f "$ERIS" ] || { echo "usage: $0 <LRECOVERY.EPB> <project_eris_kernel_v47.img>"; exit 2; }
HERE="$(cd "$(dirname "$0")/.." && pwd)"
if [ -n "${KERNEL_TEST_TMP:-}" ]; then
  mkdir -p "${KERNEL_TEST_TMP}"
  W="$(mktemp -d "${KERNEL_TEST_TMP}/lpsx-kernel.XXXXXX")"
else
  W="$(mktemp -d)"
fi
python3 -c "import zipfile,sys; open(sys.argv[2],'wb').write(zipfile.ZipFile(sys.argv[1]).read('boot.img'))" "$EPB" "$W/stock.img"
python3 -c "import sys; d=open(sys.argv[1],'rb').read(); open(sys.argv[2],'wb').write(d + bytes(8388608 - len(d)))" "$ERIS" "$W/eris.img"
python3 -c "import sys; d=bytearray(open(sys.argv[1],'rb').read()); d[4000000]^=0xff; open(sys.argv[2],'wb').write(d)" "$W/stock.img" "$W/patch.img"
python3 -c "import sys; d=bytearray(open(sys.argv[1],'rb').read()); d[4000]^=0xff; open(sys.argv[2],'wb').write(d)" "$W/stock.img" "$W/legacy.img"
cp "$HERE/scripts/kernel.sh" "$W/"
TEST_IMAGE="${KERNEL_TEST_IMAGE:-psc-rootfs:dump}"
TEST_PLATFORM="${KERNEL_TEST_PLATFORM:-linux/arm/v7}"
docker run --rm --platform "$TEST_PLATFORM" -v "$W":/w "$TEST_IMAGE" /bin/sh -c '
export PATH=/bin:/sbin:/usr/bin:/usr/sbin LPSX_HOME=/tmp/stick/lpsx KERNEL_BOOT1=/tmp/b1 KERNEL_BOOT2=/tmp/b2 KERNEL_PARTDIR=/tmp/parts KERNEL_MMCDIR=/tmp/mmc
K="sh /w/kernel.sh"; pass=0; bad=0
ok() { if eval "$2"; then echo "PASS $1"; pass=$((pass+1)); else echo "FAIL $1"; bad=$((bad+1)); fi; }
m() { md5sum < "$1" | cut -d" " -f1; }
reset() {
  rm -rf /tmp/stick /tmp/parts /tmp/mmc; mkdir -p /tmp/stick/lpsx /tmp/parts /tmp/mmc; cp /w/eris.img /tmp/b1; cp /w/stock.img /tmp/b2
  ln -s /tmp/b1 /tmp/parts/BOOTIMG1; ln -s /tmp/b2 /tmp/parts/BOOTIMG2
  for p in SEC_RO MISC TEE1 TEE2 ROOTFS1 ROOTFS2 USRDATA; do head -c 262144 /dev/urandom > /tmp/parts/$p; done
  for b in mmcblk0boot0 mmcblk0boot1; do head -c 131072 /dev/urandom > /tmp/mmc/$b; done
}
S=$(m /w/stock.img); E=$(m /w/eris.img); P=$(m /w/patch.img); L=$(m /w/legacy.img)
export KERNEL_PATCH_MD5=$P KERNEL_LEGACY_PATCH_MD5=$L
echo "stock $S   eris(padded) $E"
reset
out=$($K status); ok "status: BOOTIMG2 recognised as stock" "echo \"\$out\" | grep -q boot2=stock"
out=$($K status); ok "status: no recovery copy on an empty stick" "echo \"\$out\" | grep -qx recovery=none"
out=$($K restore-stock); ok "restore-stock succeeds" "echo \"\$out\" | grep -q \"^ok \""
ok "  BOOTIMG1 now = stock" "[ \$(m /tmp/b1) = $S ]"
ok "  backup of the previous kernel kept and verified" "[ \$(m /tmp/stick/lpsx/backup/kernel/BOOTIMG1-$E.img) = $E ]"
ok "  steps reported in order" "[ \"\$(echo \"\$out\" | grep ^step | tr \"\\n\" \" \")\" = \"step firmware step backup step write step verify \" ]"
ok "  firmware backup: 11 partitions in MANIFEST, each file matches" "[ \$(grep -c img /tmp/stick/lpsx/backup/firmware/MANIFEST) = 11 ] && (cd /tmp/stick/lpsx/backup/firmware && grep img MANIFEST | while read h z f; do [ \$(md5sum < \$f | cut -d\" \" -f1) = \$h ] || exit 1; done)"
ok "  the firmware copy of BOOTIMG1 is the kernel from before the write" "[ \$(m /tmp/stick/lpsx/backup/firmware/BOOTIMG1.img) = $E ]"
out=$($K status); ok "  status: the firmware backup has Sony BOOTIMG2" "echo \"\$out\" | grep -qx recovery=ready"
out=$($K restore-stock || true); ok "restore-stock again: refused (same)" "echo \"\$out\" | grep -q \"error same\""
out=$($K restore-backup /tmp/stick/lpsx/backup/kernel/BOOTIMG1-$E.img); ok "restore-backup: back to the previous kernel" "[ \$(m /tmp/b1) = $E ] && echo \"\$out\" | grep -q \"^ok \""
ok "  that also backed up the stock kernel first" "[ -f /tmp/stick/lpsx/backup/kernel/BOOTIMG1-$S.img ]"
reset; out=$(KERNEL_FAULT=write $K restore-stock || true)
ok "fault in the write: reported (write), previous kernel written back" "echo \"\$out\" | grep -q \"error write\" && [ \$(m /tmp/b1) = $E ]"
reset; out=$(KERNEL_FAULT=revert $K restore-stock || true)
ok "fault in the write and in the write-back: reported (revert)" "echo \"\$out\" | grep -q \"error revert\""
reset; out=$(KERNEL_FAULT=backup $K restore-stock || true)
ok "backup does not verify: nothing written" "echo \"\$out\" | grep -q \"error backup\" && [ \$(m /tmp/b1) = $E ] && ! ls /tmp/stick/lpsx/backup/kernel/*.img >/dev/null 2>&1"
reset; out=$(KERNEL_FAULT=firmware $K restore-stock || true)
ok "firmware copy does not verify: nothing written, no MANIFEST" "echo \"\$out\" | grep -q \"error backup\" && [ \$(m /tmp/b1) = $E ] && [ ! -f /tmp/stick/lpsx/backup/firmware/MANIFEST ]"
reset; printf X | dd of=/tmp/b2 bs=1 seek=5000 conv=notrunc 2>/dev/null; out=$($K restore-stock || true)
ok "BOOTIMG2 not stock: refused, nothing written" "echo \"\$out\" | grep -q \"error boot2\" && [ \$(m /tmp/b1) = $E ]"
reset; head -c 8388608 /dev/zero > /tmp/notkernel.img; out=$($K restore-backup /tmp/notkernel.img || true)
ok "restore-backup of a non-kernel file: refused" "echo \"\$out\" | grep -q \"error image\" && [ \$(m /tmp/b1) = $E ]"
reset; mkdir -p /tmp/stick/lpsx/backup/kernel; printf junk > /tmp/stick/lpsx/backup/kernel/BOOTIMG1-$E.img
out=$($K restore-stock); ok "a bad file with the backup name is never overwritten" "[ \"\$(cat /tmp/stick/lpsx/backup/kernel/BOOTIMG1-$E.img)\" = junk ] && ls /tmp/stick/lpsx/backup/kernel/BOOTIMG1-$E-*.img >/dev/null"
reset; out=$($K status); ok "patch: none on the stick, status patch=none" "echo \"\$out\" | grep -q patch=none"
out=$($K patch || true); ok "  patch without the image: refused, nothing written" "echo \"\$out\" | grep -q \"error image\" && [ \$(m /tmp/b1) = $E ]"
reset; mkdir -p /tmp/stick/lpsx/kernel; cp /w/patch.img /tmp/stick/lpsx/kernel/BOOTIMG1-lpsx-otg.img
out=$($K status); ok "patch on the stick: status patch=ready" "echo \"\$out\" | grep -q patch=ready"
out=$($K patch); ok "patch succeeds" "echo \"\$out\" | grep -q \"^ok \" && [ \$(m /tmp/b1) = $P ]"
ok "  steps reported in order" "[ \"\$(echo \"\$out\" | grep ^step | tr \"\\n\" \" \")\" = \"step firmware step backup step write step verify \" ]"
ok "  backup of the previous kernel kept" "[ \$(m /tmp/stick/lpsx/backup/kernel/BOOTIMG1-$E.img) = $E ]"
out=$($K status); ok "  status patch=installed" "echo \"\$out\" | grep -q patch=installed"
out=$($K patch || true); ok "  patch again: refused (same)" "echo \"\$out\" | grep -q \"error same\""
out=$($K restore-stock); ok "  restore-stock takes it off" "[ \$(m /tmp/b1) = $S ] && [ -f /tmp/stick/lpsx/backup/kernel/BOOTIMG1-$P.img ]"
reset; mkdir -p /tmp/stick/lpsx/kernel; cp /w/eris.img /tmp/stick/lpsx/kernel/BOOTIMG1-lpsx-otg.img
out=$($K status); ok "another image under the patch name: status patch=none" "echo \"\$out\" | grep -q patch=none"
out=$($K patch || true); ok "  patch refused (image), nothing written" "echo \"\$out\" | grep -q \"error image\" && [ \$(m /tmp/b1) = $E ]"
reset; mkdir -p /tmp/stick/lpsx/kernel; cp /w/patch.img /tmp/stick/lpsx/kernel/BOOTIMG1-lpsx-otg.img
printf X | dd of=/tmp/b2 bs=1 seek=5000 conv=notrunc 2>/dev/null; out=$($K patch || true)
ok "patch with BOOTIMG2 not stock: refused, nothing written" "echo \"\$out\" | grep -q \"error boot2\" && [ \$(m /tmp/b1) = $E ]"
reset; mkdir -p /tmp/stick/lpsx/kernel
cp /w/patch.img /tmp/stick/lpsx/kernel/BOOTIMG1-lpsx-otg.img
out=$($K status); ok "first install offers one versioned rear boot image" "echo \"\$out\" | grep -qx patch_version=none && echo \"\$out\" | grep -qx patch_available=v2"
cp /w/legacy.img /tmp/b1
out=$($K status); ok "legacy installation can upgrade directly" "echo \"\$out\" | grep -qx patch_version=v1 && echo \"\$out\" | grep -qx patch_available=v2 && echo \"\$out\" | grep -qx patches=rear-boot"
out=$($K apply-patches rear-boot v2-rc4 || true); ok "unexpected target version refuses write" "echo \"\$out\" | grep -q \"error image\" && [ \$(m /tmp/b1) = $L ]"
out=$($K apply-patches rear-boot v2); ok "rear boot includes the USB suspend correction" "[ \$(m /tmp/b1) = $P ] && [ \$(m /tmp/stick/lpsx/backup/kernel/BOOTIMG1-$L.img) = $L ]"
out=$($K status); ok "current build has no update" "echo \"\$out\" | grep -qx patch_version=v2 && echo \"\$out\" | grep -qx patch_available=none && echo \"\$out\" | grep -qx patch=installed"
out=$($K apply-patches none); ok "clearing rear boot restores stock" "[ \$(m /tmp/b1) = $S ] && [ \$(m /tmp/b2) = $S ]"
out=$($K apply-patches rear-boot,usb-suspend); ok "old combined identifier installs only the current build" "[ \$(m /tmp/b1) = $P ]"
out=$($K apply-patches usb-suspend || true); ok "suspend cannot be installed separately" "echo \"\$out\" | grep -q \"error image\" && [ \$(m /tmp/b1) = $P ]"
out=$($K apply-patches || true); ok "missing selection cannot restore stock" "echo \"\$out\" | grep -q \"error image\" && [ \$(m /tmp/b1) = $P ]"
cp /w/legacy.img /tmp/stick/lpsx/kernel/BOOTIMG1-lpsx-otg.img
out=$($K apply-patches rear-boot || true); ok "legacy file cannot downgrade a current patch" "echo \"\$out\" | grep -q \"error image\" && [ \$(m /tmp/b1) = $P ]"
cp /w/legacy.img /tmp/b1
out=$($K status); ok "old USB file offers no update" "echo \"\$out\" | grep -qx patch_available=none && echo \"\$out\" | grep -qx patch_version=v1"
echo "passed $pass, failed $bad"; [ $bad = 0 ]'
rc=$?; rm -rf "$W"; exit $rc
