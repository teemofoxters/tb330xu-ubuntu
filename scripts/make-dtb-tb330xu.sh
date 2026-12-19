#!/bin/bash
# Derive the TB330XU (LTE, ROW LK + ROW DTBO) device tree table from stock TB330XU vendor_boot-debug.img DTB.
#
# usage: make-dtb-tb330xu.sh <stock dtb table> <out dtb table>
#
# Changes applied for Ubuntu bring-up on TB330XU (MT6768 LTE):
#   1. Remove dvfsrc-vcore-supply and req-vcore from mmc@11230000 (eMMC) and mmc@11240000 (SD)
#      so fw_devlink does not block eMMC probe when mtk_dramc/dvfsrc are not loaded in stage1.
#   2. Mark ldo_vdram2 (DRAM VDDQ) regulator-always-on so regulator_late_cleanup (~30s)
#      does not power off DRAM when mtk_dramc is not loaded.
#   3. Disable mmc@11240000 (SD card slot) for first bring-up stability (root is on eMMC).
#   4. Disable modem/CCCI IPC nodes (ccifdriver, cldmadriver, ccci-scp, radio_md_cfg,
#      modem_temp_share) so LTE modem hardware does not interfere with initial Ubuntu boot.
#
# Note: Unlike tb330fu-ubuntu (which runs on CN LK + CN DTBO), TB330XU runs ROW LK + ROW DTBO,
# so CN-specific stub nodes (/mt6370_pmu_dts, /panel@0) are NOT needed.
set -euo pipefail

[ $# -eq 2 ] || { echo "usage: $0 <stock dtb table> <out dtb table>" >&2; exit 1; }
in=$1
out=$2

for cmd in fdtput dtc python3; do
    command -v "$cmd" >/dev/null 2>&1 || { echo "missing required tool: $cmd" >&2; exit 1; }
done

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
fdt=$tmp/fdt.dtb

python3 -I - "$in" "$fdt" <<'PY'
import struct, sys
t = open(sys.argv[1], "rb").read()
magic, total, hs, es, cnt, eo, pg, ver = struct.unpack(">8I", t[:32])
assert magic == 0xd7b7ab1e and cnt == 1 and total == len(t), (hex(magic), cnt, total, len(t))
size, off = struct.unpack(">2I", t[eo:eo + 8])
open(sys.argv[2], "wb").write(t[off:off + size])
PY

# 1. Remove dvfsrc-vcore-supply and req-vcore from MMC controllers
for n in /mmc@11230000 /mmc@11240000; do
    fdtput -d "$fdt" "$n" dvfsrc-vcore-supply req-vcore
done

# 2. Keep DRAM VDDQ regulator always-on (prevents crash at t=30s regulator_late_cleanup)
fdtput "$fdt" /pwrap@1000d000/mt6358-pmic/mt6358regulator/ldo_vdram2 regulator-always-on

# 3. Keep mmc@11240000 (microSD card slot) enabled (dvfsrc-vcore-supply already removed above)

# 4. Keep LTE modem IPC / CCCI nodes enabled (/ccifdriver, /cldmadriver, /radio_md_cfg, /modem_temp_share);
#    remove dvfsrc-vcore-supply from /mddriver so fw_devlink does not defer its probe;
#    only disable /ccci-scp since SCP firmware is not loaded.
fdtput -d "$fdt" /mddriver dvfsrc-vcore-supply
fdtput -t s "$fdt" /ccci-scp status disabled

# Re-wrap into Android DT table preserving stock header & entry metadata
python3 -I - "$fdt" "$in" "$out" <<'PY'
import struct, sys
fdt = open(sys.argv[1], "rb").read()
ref = open(sys.argv[2], "rb").read()
magic, total, hs, es, cnt, eo, pg, ver = struct.unpack(">8I", ref[:32])
r_size, r_off, r_id, r_rev, c0, c1, c2, c3 = struct.unpack(">8I", ref[eo:eo + 32])
assert struct.unpack(">I", fdt[4:8])[0] == len(fdt)
out_bytes = (
    struct.pack(">8I", magic, 64 + len(fdt), hs, es, 1, eo, pg, ver)
    + struct.pack(">8I", len(fdt), 64, r_id, r_rev, c0, c1, c2, c3)
    + fdt
)
open(sys.argv[3], "wb").write(out_bytes)
print(f"TB330XU DT table built: {len(out_bytes)} bytes (FDT {len(fdt)} bytes)")
PY
