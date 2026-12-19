#!/bin/bash
set -euo pipefail

M=/usr/lib/tb330fu/modem
MODS=(
    tb330xu_mdstub
    ccci_util_lib
    mt6577_auxadc
    ccci_auxadc
    rps_perf
    ccmni
    ccci_md_all
    ccci_ccif
    ccci_cldma
    clkbuf
    tb330xu_spmdeps
    mtk_dramc
    MTK_INTERNAL_SPM
    dvfsrc-opp-mt6768
    mtk-dvfsrc
    mtk-dvfsrc-start
)

for m in "${MODS[@]}"; do
    base="${m//-/_}"
    if ! lsmod | awk '{print $1}' | grep -qx "$base"; then
        insmod "$M/$m.ko"
    fi
done

python3 /usr/libexec/tb330xu-modem-setup.py

if [ -L /system ]; then rm -f /system; fi
mkdir -p /system/bin
ln -sf /mnt/android/system_a/system/bin/bootstrap/linker64 /system/bin/linker64
ln -sfn /mnt/android/system_a/system/lib64 /system/lib64

python3 - <<'PY'
d = bytearray(open("/mnt/android/vendor_a/bin/ccci_mdinit", "rb").read())
if d[0x2c074:0x2c078] == bytes.fromhex("00080054"):
    d[0x2c074:0x2c078] = bytes.fromhex("40000014")
open("/run/ccci_mdinit", "wb").write(d)
PY
chmod 755 /run/ccci_mdinit

P=/mnt/android/system_a/system/lib64:/mnt/android/system_a/system/lib64/bootstrap:/mnt/android/vendor_a/lib64
pkill -9 ccci_rpcd 2>/dev/null || true
pkill -9 ccci_mdinit 2>/dev/null || true
sleep 0.3

LD_LIBRARY_PATH="$P" /mnt/android/vendor_a/bin/ccci_rpcd 0 >/run/ccci_rpcd.log 2>&1 &
sleep 0.5
LD_LIBRARY_PATH="$P" /run/ccci_mdinit 0 >/run/ccci_mdinit.log 2>&1 &

for _ in $(seq 1 30); do
    if [ "$(cat /sys/kernel/ccci/boot 2>/dev/null || true)" = "md1:4" ]; then
        echo "TB330XU modem: READY (md1:4)"
        python3 - <<'PY' || true
import os, time
fd = os.open("/dev/ttyC0", os.O_RDWR | os.O_NONBLOCK)
for c in (b"ATE0\r\n", b"AT+CFUN=1\r\n"):
    os.write(fd, c)
    time.sleep(0.4)
os.close(fd)
PY
        exit 0
    fi
    sleep 0.5
done

echo "TB330XU modem: warning: state=$(cat /sys/kernel/ccci/boot 2>/dev/null || true)"
exit 0
