#!/bin/bash
# Build the full Ubuntu vendor_boot.img for Lenovo Tab M11 LTE (TB330XU, MT6768, ZUI 17.0.102).
# Adapted from Barley-Project/tb330fu-ubuntu/vendor-boot/build-vendor-boot.sh.
#
# Differences vs TB330FU:
#   - Uses TB330XU stock vendor_boot-debug.img (ZUI 17.0.102) fragments & hashes
#   - Uses make-dtb-tb330xu.sh (ROW LK + ROW DTBO, modem CCCI/IPC nodes disabled, no CN stubs)
#   - Defaults INTPOL_APPLY=0 in stage1.sh (ROW LK already configures INT_POL; dump=1 still logs it)
#
# Never flashes anything.
set -uo pipefail
PORT_DIR="$(cd "$(dirname "$0")" && pwd)"
TB_ROOT="${TB_ROOT:-$PORT_DIR/../tb330fu-ubuntu}"
. "$TB_ROOT/scripts/lib/common.sh"

HERE=$TB_ROOT/vendor-boot
STOCK=${TB_STOCK_VENDOR_BOOT:-$PORT_DIR/../stock_xu/vendor_boot-debug.img}
BUSYBOX=${TB_BUSYBOX:-$TB_WORK/busybox/busybox}
STAGE1=${TB_STAGE1:-$HERE/stage1.sh}
CC=${CC:-aarch64-linux-gnu-gcc}
OUT=${TB_OUT_VENDOR_BOOT:-$PORT_DIR/../dist_xu/vendor_boot_tb330xu_ubuntu.img}
TB_ROOT_LABEL=${TB330XU_ROOT_LABEL:-TB330XU_UBUNTU}
W=${TB_STAGE:-$TB_WORK/stage-xu}
OWN_MODULES="tb330fu_ovl tb330fu_con tb330fu_fb simpledrm tb330fu_blklog tb330fu_harvest tb330fu_intpol"

CMDLINE='bootopt=64S3,32N2,64N2 rdinit=/tb330fu-init printk.devkmsg=on log_buf_len=2m cpuidle.off=1 initcall_debug=0 systemd.log_target=kmsg systemd.log_level=info irqaffinity=7 systemd.journald.forward_to_kmsg=1 systemd.journald.max_level_kmsg=info ignore_loglevel systemd.mask=systemd-pstore.service lsm=bpf'

need python3 lz4 cpio sha256sum "$CC" truncate fdtput file strings xxd gzip
note "1. pre-flight (TB330XU)"
chk "mkbootimg.py (AOSP android15-release)" 37d84b3d162e0bc62e36c1f4e1c63c85ea0caa9f29be023eb2f8efe006ad948c "$(sha "$TB_MKBOOTIMG")"
[ -f "$STOCK" ] || die "stock TB330XU vendor_boot-debug.img not found: $STOCK"
[ -f "$BUSYBOX" ] || die "BusyBox not found: $BUSYBOX (run scripts/build-busybox.sh)"
[ -f "$TB_UPSTREAM/src/boot/init.c" ] || die "upstream sources missing (run scripts/kernel/fetch-upstream.sh)"
for m in $OWN_MODULES; do [ -f "$TB_MODOUT/$m.ko" ] || die "$TB_MODOUT/$m.ko missing (run scripts/build-modules.sh)"; done
file "$BUSYBOX" 2>/dev/null | grep -q -E 'ARM aarch64.*(statically linked|static-pie linked)' || die "BusyBox is not a static aarch64 executable"
for m in $OWN_MODULES; do
    vm=$(strings -a "$TB_MODOUT/$m.ko" | grep '^vermagic=' | head -1)
    chk "$m.ko vermagic matches target kernel" "vermagic=$TB_KREL_TARGET $TB_VERMAGIC_FLAGS" "$vm"
done
[ $fail_count -eq 0 ] || { echo "PRE-FLIGHT FAILED - nothing built."; exit 2; }

rm -rf "$W"; mkdir -p "$W/unpack" "$W/vr00" "$W/stage" "$(dirname "$OUT")"

note "2. unpack stock TB330XU vendor_boot-debug.img"
python3 -I "$TB_UNPACK_BOOTIMG" --boot_img "$STOCK" --out "$W/unpack" > "$W/unpack.info.txt" || die "unpack failed"
RD0=$W/unpack/vendor_ramdisk00
RD1=$W/unpack/vendor_ramdisk01
chk "TB330XU ZUI 17.0.102 platform fragment" ee18593eb6e1b54d8e89403f2837a0bd15a4739b9dcf544eb204e21dc20425b4 "$(sha "$RD0")"
chk "TB330XU ZUI 17.0.102 recovery fragment" 0716e30865e0cd3b7e69da68e94063b1d2363bff489e61d4edff097de37ad57f "$(sha "$RD1")"
chk "TB330XU stock dtb table" e52da954bc80b35f71cfeb12df3213410a08df2963de45f8bfa3f5992b271636 "$(sha "$W/unpack/dtb")"
if [ $fail_count -ne 0 ]; then
    [ -n "${TB_ALLOW_OTHER_FIRMWARE:-}" ] || die "unexpected TB330XU stock vendor_boot (set TB_ALLOW_OTHER_FIRMWARE=1 to override)"
    echo "WARNING: continuing with a different TB330XU stock image"; fail_count=0
fi
( cd "$W/vr00" && lz4 -dc "$RD0" 2>/dev/null | cpio -idm --quiet 2>/dev/null )

note "3. stage tree (ramdisk fragment 2 for TB330XU)"
S=$W/stage
mkdir -p "$S/bin" "$S/etc" "$S/lib/modules"
"$CC" -static -O2 -s -Wall -Wextra -Werror -o "$S/init" "$TB_UPSTREAM/src/boot/init.c" || die "init.c did not build"
cp "$S/init" "$S/tb330fu-init"
cp "$BUSYBOX" "$S/bin/busybox"
sid=$(sha "$STAGE1" | cut -c1-8)
# On ROW LK (TB330XU), default INTPOL_APPLY=0 (dump=1 still logs INT_POL state safely)
# Also update hardcoded internal eMMC label guard in stage1.sh to match TB_ROOT_LABEL
sed -e "s/@STAGE1_ID@/${sid}-xu/g" \
    -e 's/INTPOL_APPLY="${INTPOL_APPLY:-1}"/INTPOL_APPLY="${INTPOL_APPLY:-0}"/' \
    -e "s/LABEL=TB330FU_KDE/LABEL=${TB_ROOT_LABEL:-TB330XU_UBUNTU}/g" \
    "$STAGE1" > "$S/etc/stage1.sh"
sed -e "s/@ROOT_LABEL@/${TB_ROOT_LABEL:-TB330XU_UBUNTU}/" \
    -e "s/@ROOT_UUID@/${TB_ROOT_UUID:-7292ba20-d80a-45be-8002-000000000024}/" \
    "$HERE/stage1.conf.in" > "$S/etc/tb330fu-stage1.conf"

while IFS= read -r m; do
    [ -n "$m" ] || continue
    [ -f "$W/vr00/lib/modules/$m" ] || die "vendor module $m not in TB330XU platform fragment"
    cp "$W/vr00/lib/modules/$m" "$S/lib/modules/$m"
done < "$HERE/modules.vendor"
for m in $OWN_MODULES; do cp "$TB_MODOUT/$m.ko" "$S/lib/modules/$m.ko"; done
cp "$HERE/modules.load.native" "$HERE/modules.load.display" "$HERE/modules.load.extra" "$S/lib/modules/"
# Support Novatek NT36523N touchscreen panels (common on TB330XU) alongside Himax
echo "nvt_36523n.ko" >> "$S/lib/modules/modules.load.extra"

find "$S" -type d -exec chmod 0755 {} +
find "$S" -type f -exec chmod 0644 {} +
chmod 0755 "$S/init" "$S/tb330fu-init" "$S/bin/busybox" "$S/etc/stage1.sh"

note "4. cpio + lz4 (legacy)"
find "$S" -exec touch -h -d '@0' {} +
( cd "$S" && find . -print0 | LC_ALL=C sort -z | cpio --null -o -H newc --owner=0:0 --reproducible > "$W/fragment02.cpio" ) 2>&1 | tail -1
lz4 -l -12 -f "$W/fragment02.cpio" "$W/fragment02.lz4" 2>&1 | tail -1

note "5. TB330XU device tree table"
bash "$PORT_DIR/make-dtb-tb330xu.sh" "$W/unpack/dtb" "$W/dtb_table.bin" || die "make-dtb-tb330xu failed"

note "6. mkbootimg (header v4, 64 MiB)"
python3 "$TB_MKBOOTIMG" --vendor_boot "$W/vendor_boot.raw" \
    --header_version 4 --pagesize 0x00001000 --base 0x00000000 \
    --kernel_offset 0x40080000 --ramdisk_offset 0x47c80000 --tags_offset 0x4bc80000 \
    --dtb_offset 0x000000004bc80000 --vendor_cmdline "$CMDLINE" --board '' \
    --dtb "$W/dtb_table.bin" \
    --vendor_bootconfig "$W/unpack/bootconfig" \
    --ramdisk_type 1 --ramdisk_name '' --vendor_ramdisk_fragment "$RD0" \
    --ramdisk_type 2 --ramdisk_name recovery --vendor_ramdisk_fragment "$RD1" \
    --ramdisk_type 1 --ramdisk_name init_boot --vendor_ramdisk_fragment "$W/fragment02.lz4" || die "mkbootimg failed"
truncate -s 67108864 "$W/vendor_boot.raw"

cp "$W/vendor_boot.raw" "$OUT"
sha256sum "$OUT" | tee "$OUT.sha256"
echo "DONE: $OUT (64 MiB)"
