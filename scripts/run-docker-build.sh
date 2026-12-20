#!/bin/bash
# One-command Docker builder for Lenovo Tab M11 (TB330XU LTE or TB330FU Wi-Fi):
# builds out-of-tree kernel modules, static BusyBox, and Ubuntu vendor_boot.img.
#
# Usage:
#   bash scripts/run-docker-build.sh        # builds TB330XU (LTE, default)
#   TARGET=fu bash scripts/run-docker-build.sh  # builds TB330FU (Wi-Fi)
#
# Requires Docker to be running. Never flashes anything.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TARGET="${TARGET:-xu}"

case "$TARGET" in
    xu|XU)
        STOCK_DIR="/work/stock_xu"
        DIST_DIR="/work/dist_xu"
        LABEL="TB330XU_UBUNTU"
        VB_SCRIPT="/work/scripts/build-vendor-boot-tb330xu.sh"
        ;;
    fu|FU)
        STOCK_DIR="/work/stock_fu"
        DIST_DIR="/work/dist_fu"
        LABEL="TB330FU_UBUNTU"
        VB_SCRIPT="/work/scripts/build-vendor-boot-tb330fu.sh"
        ;;
    *)
        echo "Unknown TARGET=$TARGET (use xu or fu)" >&2
        exit 1
        ;;
esac

docker build --platform linux/amd64 -t tb330xu-builder "$ROOT/scripts"
docker run --rm --platform linux/amd64 \
    -v "$ROOT:/work" \
    -e TB_WORK=/work/build_work \
    -e TB_FIRMWARE="$STOCK_DIR" \
    -e TB_DIST="$DIST_DIR" \
    -e TB_ROOT_LABEL="$LABEL" \
    -e TB_ROOT_UUID=7292ba20-d80a-45be-8002-000000000024 \
    -e VB_SCRIPT="$VB_SCRIPT" \
    tb330xu-builder bash -lc '
        set -euo pipefail
        cd /work/tb330fu-ubuntu
        sed -i "s/Linux on TB330FU/Linux on Tab M11/" kernel-modules/console/tb330fu_con.c
        scripts/kernel/fetch-toolchain.sh
        scripts/kernel/fetch-kernel-source.sh
        scripts/kernel/extract-kernel-data.sh
        scripts/kernel/prepare-kernel-tree.sh
        scripts/kernel/fetch-upstream.sh
        scripts/build-busybox.sh
        scripts/build-modules.sh gkiunlock intpol blklog harvest ovl con fb simpledrm panfrost ppmtemp spmstub
        bash "$VB_SCRIPT"
    '
