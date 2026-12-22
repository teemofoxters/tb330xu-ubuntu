#!/bin/bash
set -euo pipefail

cd /work/tb330fu-ubuntu
. scripts/lib/common.sh
kbuild_env

OUT=/work/dist_xu/modules
mkdir -p "$OUT"
BUILD=/tmp/xb
rm -rf "$BUILD"
mkdir -p "$BUILD"

build_mod() {
    local name="$1"
    local ko_in="$2"
    local ko_out="$3"
    local extra="${4:-}"
    local bdir="$BUILD/$name"
    mkdir -p "$bdir"
    cp -a "$TB_KDIR" "$bdir/kdir"
    echo "=== Building $name -> $ko_out ==="
    (
        cd /tmp
        make -C "$bdir/kdir" M="$bdir/m" $extra modules LOCALVERSION="" 2>&1 | tail -40
        exit "${PIPESTATUS[0]}"
    )
    [ -f "$bdir/m/$ko_in" ] || die "Missing built module: $bdir/m/$ko_in"
    "$TB_CLANG/llvm-objcopy" --strip-debug "$bdir/m/$ko_in" "$bdir/$ko_in.stripped"
    python3 -I /work/tb330fu-ubuntu/scripts/patch-vermagic.py \
        "$bdir/$ko_in.stripped" "$OUT/$ko_out" \
        "$TB_KREL_BUILD" "$TB_KREL_TARGET" "$TB_VERMAGIC_FLAGS"
    local vm
    vm=$(strings -a "$OUT/$ko_out" | grep '^vermagic=' | head -1)
    echo "  VERMAGIC: $vm"
    [ "$vm" = "vermagic=$TB_KREL_TARGET $TB_VERMAGIC_FLAGS" ] || die "vermagic mismatch for $ko_out"
    ls -la "$OUT/$ko_out"
}

# 1. tb330xu_spmdeps_v2.ko (6 stubs; omit mtk_enter_idle_state since mtk_cpuidle.ko exports it)
M1="$BUILD/tb330xu_spmdeps_v2/m"
mkdir -p "$M1"
python3 - <<'PY'
src = "/work/repo-publish/kernel-modules/spmdeps/tb330xu_spmdeps.c"
txt = open(src, "r").read()
old = """int mtk_enter_idle_state(int idx) { return 0; }
EXPORT_SYMBOL(mtk_enter_idle_state);

"""
assert old in txt, "mtk_enter_idle_state block not found"
txt = txt.replace(old, "", 1)
txt = txt.replace("loaded 8 no-op stubs", "loaded 6 no-op stubs (no mtk_enter_idle_state)")
open("/tmp/xb/tb330xu_spmdeps_v2/m/tb330xu_spmdeps_v2.c", "w").write(txt)
PY
echo "obj-m += tb330xu_spmdeps_v2.o" > "$M1/Makefile"
build_mod tb330xu_spmdeps_v2 tb330xu_spmdeps_v2.ko tb330xu_spmdeps_v2.ko

# 2. tb330fu_iio.ko
M2="$BUILD/tb330fu_iio/m"
mkdir -p "$M2"
cp /work/build_work/upstream/nevedoma-zverushka/modules/tb330fu_iio/tb330fu_iio.c "$M2/"
cp /work/build_work/upstream/nevedoma-zverushka/modules/tb330fu_iio/Makefile "$M2/"
cp /work/build_work/upstream/nevedoma-zverushka/src/sensors/tb330fu_sensor_feed.h "$M2/"
sed -i 's|#include "../../src/sensors/tb330fu_sensor_feed.h"|#include "tb330fu_sensor_feed.h"|' "$M2/tb330fu_iio.c"
build_mod tb330fu_iio tb330fu_iio.ko tb330fu_iio.ko

# 3. v4l2loopback-tb330fu.ko
M3="$BUILD/v4l2loopback/m"
mkdir -p "$M3"
cp -a /work/build_work/upstream/nevedoma-zverushka/modules/v4l2loopback-tb330fu/. "$M3/"
# Handle potential missing CRCs in extra.symvers if V4L2/dma-buf symbols need them
EXTRA3=""
if [ -f "$TB_KDATA/boot-debug/exports.json" ] && [ -n "${V4L2_EXTRA_SYMS:-}" ]; then
    python3 -I /work/tb330fu-ubuntu/scripts/kernel/make-extra-symvers.py \
        "$TB_KDATA/boot-debug/exports.json" "$BUILD/v4l2loopback/extra.symvers" $V4L2_EXTRA_SYMS
    EXTRA3="KBUILD_EXTRA_SYMBOLS=$BUILD/v4l2loopback/extra.symvers"
fi
build_mod v4l2loopback v4l2loopback.ko v4l2loopback-tb330fu.ko "$EXTRA3"

echo "=== ALL 3 EXTRA MODULES BUILT OK ==="
sha256sum "$OUT/tb330xu_spmdeps_v2.ko" "$OUT/tb330fu_iio.ko" "$OUT/v4l2loopback-tb330fu.ko"
