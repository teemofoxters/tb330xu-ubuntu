#!/bin/bash
# One-command Docker builder for TB330XU out-of-tree kernel modules, static BusyBox, and Ubuntu vendor_boot.img.
# Requires Docker Desktop to be running. Never flashes anything.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
docker build --platform linux/amd64 -t tb330xu-builder "$ROOT/scripts"
docker run --rm --platform linux/amd64 \
    -v "$ROOT:/work" \
    -e TB_WORK=/work/build_work \
    -e TB_FIRMWARE=/work/stock_xu \
    -e TB_DIST=/work/dist_xu \
    -e TB_ROOT_LABEL=TB330XU_UBUNTU \
    -e TB_ROOT_UUID=7292ba20-d80a-45be-8002-000000000024 \
    tb330xu-builder bash -lc '
        set -euo pipefail
        cd /work/tb330fu-ubuntu
        scripts/kernel/fetch-toolchain.sh
        scripts/kernel/fetch-kernel-source.sh
        scripts/kernel/extract-kernel-data.sh
        scripts/kernel/prepare-kernel-tree.sh
        scripts/kernel/fetch-upstream.sh
        scripts/build-busybox.sh
        scripts/build-modules.sh gkiunlock intpol blklog harvest ovl con fb simpledrm panfrost
        bash /work/scripts/build-vendor-boot-tb330xu.sh
    '
