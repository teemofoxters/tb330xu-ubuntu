#!/bin/bash
# One-command Docker builder for Lenovo Tab M11 (TB330XU LTE or TB330FU Wi-Fi):
# builds out-of-tree kernel modules, static BusyBox, and Ubuntu vendor_boot.img.
#
# Usage:
#   bash scripts/run-docker-build.sh            # builds TB330XU (LTE, default)
#   TARGET=fu bash scripts/run-docker-build.sh  # builds TB330FU (Wi-Fi)
#
# Requires Docker to be running. Never flashes anything.
set -euo pipefail
export PATH="/Applications/Docker.app/Contents/Resources/bin:/usr/local/bin:/opt/homebrew/bin:$PATH"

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

        # Workaround upstream fetch-toolchain.sh nested clang-r510928/clang-r510928/ dir bug
        CLANG_DIR=/work/build_work/toolchains/clang-r510928
        if [ -x "$CLANG_DIR/clang-r510928/bin/clang" ] && [ ! -x "$CLANG_DIR/bin/clang" ]; then
            mv "$CLANG_DIR/clang-r510928/"* "$CLANG_DIR/" && rmdir "$CLANG_DIR/clang-r510928"
        fi
        if [ ! -x "$CLANG_DIR/bin/clang" ]; then
            scripts/kernel/fetch-toolchain.sh || true
            if [ -x "$CLANG_DIR/clang-r510928/bin/clang" ] && [ ! -x "$CLANG_DIR/bin/clang" ]; then
                mv "$CLANG_DIR/clang-r510928/"* "$CLANG_DIR/" && rmdir "$CLANG_DIR/clang-r510928"
            fi
        fi
        [ -x "$CLANG_DIR/bin/clang" ] || { echo "ERROR: clang not found in $CLANG_DIR/bin/clang"; exit 1; }

        scripts/kernel/fetch-kernel-source.sh
        scripts/kernel/extract-kernel-data.sh
        scripts/kernel/prepare-kernel-tree.sh
        scripts/kernel/fetch-upstream.sh
        # Workaround pipefail + grep -q SIGPIPE race in upstream build-busybox.sh
        sed -i "s|qemu-aarch64 \"\$build/busybox\" --list | grep -qx \"\$app\"|qemu-aarch64 \"\$build/busybox\" --list | grep -x \"\$app\" >/dev/null|" scripts/build-busybox.sh
        [ -x /work/build_work/busybox/busybox ] || scripts/build-busybox.sh
        scripts/build-modules.sh gkiunlock intpol blklog harvest ovl con fb simpledrm panfrost ppmtemp
        bash "$VB_SCRIPT"
    '
