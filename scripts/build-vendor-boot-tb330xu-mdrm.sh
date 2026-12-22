#!/bin/bash
# Build native mediatek-drm vendor_boot image for TB330XU (154-module stock early closure).
# Never flashes anything.
set -euo pipefail

PORT_DIR="$(cd "$(dirname "$0")" && pwd)"
TB_ROOT="${TB_ROOT:-$PORT_DIR/../tb330fu-ubuntu}"
. "$TB_ROOT/scripts/lib/common.sh"

STOCK="${TB_STOCK_VENDOR_BOOT:-$PORT_DIR/../stock_xu/vendor_boot-debug.img}"
BUSYBOX="${TB_BUSYBOX:-$TB_WORK/busybox/busybox}"
MANIFEST="$TB_UPSTREAM/manifests/modules.load.native"
SRC_STAGE1="$TB_UPSTREAM/src/boot/stage1.sh"
CC="${CC:-aarch64-linux-gnu-gcc}"
OUT="${TB_OUT_VENDOR_BOOT:-$PORT_DIR/../dist_xu/vendor_boot_tb330xu_mdrm.img}"
W="$TB_WORK/stage-xu-mdrm"

CMDLINE='bootopt=64S3,32N2,64N2 rdinit=/tb330fu-init printk.devkmsg=on log_buf_len=2m cpuidle.off=1 initcall_debug=0 systemd.log_target=kmsg systemd.log_level=info systemd.mask=systemd-pstore.service enforcing=0 androidboot.selinux=permissive'

need python3 lz4 cpio sha256sum "$CC" truncate fdtput file strings xxd gzip

note "1. pre-flight (TB330XU mediatek-drm)"
chk "mkbootimg.py (AOSP android15-release)" 37d84b3d162e0bc62e36c1f4e1c63c85ea0caa9f29be023eb2f8efe006ad948c "$(sha "$TB_MKBOOTIMG")"
[ -f "$STOCK" ] || die "stock vendor_boot-debug.img not found: $STOCK"
[ -f "$BUSYBOX" ] || die "BusyBox not found: $BUSYBOX"
[ -f "$TB_UPSTREAM/src/boot/init.c" ] || die "upstream init.c missing"
[ -f "$MANIFEST" ] || die "manifest missing: $MANIFEST"
[ -f "$SRC_STAGE1" ] || die "upstream stage1.sh missing: $SRC_STAGE1"
file "$BUSYBOX" 2>/dev/null | grep -q -E 'ARM aarch64.*(statically linked|static-pie linked)' || die "BusyBox is not static aarch64"
[ "$fail_count" -eq 0 ] || { echo "PRE-FLIGHT FAILED"; exit 2; }

rm -rf "$W"
mkdir -p "$W/unpack" "$W/vr00" "$W/stage" "$W/verify" "$(dirname "$OUT")"

note "2. unpack stock TB330XU vendor_boot-debug.img"
python3 -I "$TB_UNPACK_BOOTIMG" --boot_img "$STOCK" --out "$W/unpack" > "$W/unpack.info.txt"
RD0="$W/unpack/vendor_ramdisk00"
RD1="$W/unpack/vendor_ramdisk01"
chk "TB330XU ZUI 17.0.102 platform fragment" ee18593eb6e1b54d8e89403f2837a0bd15a4739b9dcf544eb204e21dc20425b4 "$(sha "$RD0")"
chk "TB330XU ZUI 17.0.102 recovery fragment" 0716e30865e0cd3b7e69da68e94063b1d2363bff489e61d4edff097de37ad57f "$(sha "$RD1")"
chk "TB330XU stock dtb table" e52da954bc80b35f71cfeb12df3213410a08df2963de45f8bfa3f5992b271636 "$(sha "$W/unpack/dtb")"
[ "$fail_count" -eq 0 ] || die "stock vendor_boot hash mismatch"
( cd "$W/vr00" && lz4 -dc "$RD0" 2>/dev/null | cpio -idm --quiet 2>/dev/null )

note "3. stage tree (154-module closure + patched stage1.sh)"
S="$W/stage"
mkdir -p "$S/bin" "$S/etc" "$S/lib/modules"
"$CC" -static -O2 -s -Wall -Wextra -Werror -o "$S/init" "$TB_UPSTREAM/src/boot/init.c"
cp "$S/init" "$S/tb330fu-init"
cp "$BUSYBOX" "$S/bin/busybox"
ln -sf busybox "$S/bin/switch_root"

# Copy all 154 modules from vr00 and reorder extcon-mtk-usb.ko immediately before tcpci_late_sync.ko
python3 - "$MANIFEST" "$W/vr00/lib/modules" "$S/lib/modules" <<'PY'
import os, shutil, sys
manifest, src_dir, dst_dir = sys.argv[1:4]
mods = [l.strip() for l in open(manifest) if l.strip() and not l.strip().startswith("#")]
assert len(mods) == 154, f"expected 154 modules, got {len(mods)}"
for m in mods:
    sp = os.path.join(src_dir, m)
    assert os.path.isfile(sp), f"missing module in vr00: {m}"
    shutil.copy2(sp, os.path.join(dst_dir, m))
assert "extcon-mtk-usb.ko" in mods and "tcpci_late_sync.ko" in mods
mods.remove("extcon-mtk-usb.ko")
idx = mods.index("tcpci_late_sync.ko")
mods.insert(idx, "extcon-mtk-usb.ko")
open(os.path.join(dst_dir, "modules.load.native"), "w").write("\n".join(mods) + "\n")
print(f"Copied {len(mods)} modules; extcon-mtk-usb.ko placed at index {idx} before tcpci_late_sync.ko")
PY

# Patch stage1.sh: /dev/null first, non-fatal early module/provider warnings, remove CHARGER_BOOT branch
python3 - "$SRC_STAGE1" "$S/etc/stage1.sh" <<'PY'
import sys
txt = open(sys.argv[1], "r").read()

# 1. Create /dev/null FIRST before any 2>/dev/null redirection
old_nodes = """make_static_nodes() {
    bb mkdir -p /dev /dev/pts
    bb mknod /dev/kmsg    c 1 11 2>/dev/null || true"""
new_nodes = """make_static_nodes() {
    bb mkdir -p /dev /dev/pts
    bb rm -f /dev/null
    bb mknod /dev/null    c 1 3  || true
    bb chmod 666 /dev/null       || true
    bb mknod /dev/kmsg    c 1 11 2>/dev/null || true"""
assert old_nodes in txt, "make_static_nodes anchor not found"
txt = txt.replace(old_nodes, new_nodes, 1)

# 2. Non-fatal early module load & provider wait so Ubuntu + ttyGS0 still boots if 1 module warns
old_load = 'load_stock_early_modules || hold_pid1 "154-module early closure load failure"'
new_load = 'load_stock_early_modules || kmsg "TB330XU: some early modules failed, continuing"'
assert old_load in txt, "load_stock_early_modules anchor not found"
txt = txt.replace(old_load, new_load, 1)

old_wait = 'wait_for_providers || hold_pid1 "MMC provider readiness failure"'
new_wait = 'wait_for_providers || kmsg "TB330XU: provider wait timed out, trying root anyway"'
assert old_wait in txt, "wait_for_providers anchor not found"
txt = txt.replace(old_wait, new_wait, 1)

# 3. Remove CHARGER_BOOT detection and branch (always normal rw boot)
old_c1 = """CHARGER_BOOT=0
if read_charger_boot_mode; then
    kmsg "TB330FU EARLY: atag boot mode=0x$(printf '%x' "$BOOT_MODE")"
    [ "$BOOT_MODE" -eq 8 ] && CHARGER_BOOT=1
else
    kmsg "TB330FU EARLY: atag boot mode unavailable; using normal boot"
fi"""
assert old_c1 in txt, "CHARGER_BOOT detection block not found"
txt = txt.replace(old_c1, 'CHARGER_BOOT=0', 1)

start_tag = 'if [ "$CHARGER_BOOT" -eq 1 ]; then'
end_tag = '\nfi\n\nbb mkdir -p /newroot\nkmsg "TB330FU EARLY: mounting Ubuntu root'
si = txt.index(start_tag)
ei = txt.index(end_tag, si)
txt = txt[:si] + txt[ei + 4:]  # skip \nfi\n

# 4. Call busybox switch_root explicitly (symlink also added in /bin/)
old_sr = 'exec /bin/switch_root /newroot /sbin/init'
new_sr = 'exec /bin/busybox switch_root /newroot /sbin/init'
assert old_sr in txt, "switch_root anchor not found"
txt = txt.replace(old_sr, new_sr, 1)

open(sys.argv[2], "w").write(txt)
print("Patched stage1.sh successfully")
PY
sh -n "$S/etc/stage1.sh"

find "$S" -type d -exec chmod 0755 {} +
find "$S" -type f -exec chmod 0644 {} +
chmod 0755 "$S/init" "$S/tb330fu-init" "$S/bin/busybox" "$S/etc/stage1.sh"

note "4. cpio + lz4 (legacy)"
find "$S" -exec touch -h -d '@0' {} +
( cd "$S" && find . -print0 | LC_ALL=C sort -z | cpio --null -o -H newc --owner=0:0 --reproducible > "$W/fragment02.cpio" ) 2>&1 | tail -1
lz4 -l -12 -f "$W/fragment02.cpio" "$W/fragment02.lz4" 2>&1 | tail -1

note "5. TB330XU device tree table (existing proven make-dtb-tb330xu.sh)"
bash "$PORT_DIR/make-dtb-tb330xu.sh" "$W/unpack/dtb" "$W/dtb_table.bin"

note "6. mkbootimg (header v4, 64 MiB)"
python3 "$TB_MKBOOTIMG" --vendor_boot "$W/vendor_boot.raw" \
    --header_version 4 --pagesize 0x00001000 --base 0x00000000 \
    --kernel_offset 0x40080000 --ramdisk_offset 0x47c80000 --tags_offset 0x4bc80000 \
    --dtb_offset 0x000000004bc80000 --vendor_cmdline "$CMDLINE" --board '' \
    --dtb "$W/dtb_table.bin" \
    --vendor_bootconfig "$W/unpack/bootconfig" \
    --ramdisk_type 1 --ramdisk_name '' --vendor_ramdisk_fragment "$RD0" \
    --ramdisk_type 2 --ramdisk_name recovery --vendor_ramdisk_fragment "$RD1" \
    --ramdisk_type 1 --ramdisk_name init_boot --vendor_ramdisk_fragment "$W/fragment02.lz4"

RAW_SZ=$(stat -c%s "$W/vendor_boot.raw")
echo "  raw vendor_boot size: $RAW_SZ bytes (limit 67108864)"
[ "$RAW_SZ" -le 67108864 ] || die "vendor_boot exceeds 64 MiB ($RAW_SZ > 67108864)"
truncate -s 67108864 "$W/vendor_boot.raw"
cp "$W/vendor_boot.raw" "$OUT"
OUT_SZ=$(stat -c%s "$OUT")
[ "$OUT_SZ" -eq 67108864 ] || die "truncated size wrong: $OUT_SZ"

note "7. roundtrip verification"
python3 -I "$TB_UNPACK_BOOTIMG" --boot_img "$OUT" --out "$W/verify" > "$W/verify.info.txt"
lz4 -dc "$W/verify/vendor_ramdisk02" | cpio -t 2>/dev/null > "$W/verify.list.txt"
for req in 'init' 'tb330fu-init' 'bin/busybox' 'bin/switch_root' 'etc/stage1.sh' 'lib/modules/mediatek-drm.ko' 'lib/modules/modules.load.native'; do
    grep -Eq "^(\./)?${req}$" "$W/verify.list.txt" || die "roundtrip missing: $req"
done
KO_CNT=$(grep -c '\.ko$' "$W/verify.list.txt")
echo "  roundtrip .ko count: $KO_CNT"
[ "$KO_CNT" -eq 154 ] || die "expected 154 .ko in roundtrip, got $KO_CNT"

sha256sum "$OUT" | tee "$OUT.sha256"
echo "DONE: $OUT ($OUT_SZ bytes, $KO_CNT modules)"
