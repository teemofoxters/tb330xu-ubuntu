#!/bin/bash
set -u
K() { echo "TB330XU HW-EXTRAS: $*" > /dev/kmsg; echo "$*"; }

# Mount vendor_dlkm_a read-only from super if not already mounted
if [ ! -d /mnt/android/vendor_dlkm_a/lib/modules ]; then
    python3 - <<'PY' || true
import os, struct, subprocess
f = open("/dev/block/by-name/super", "rb")
f.seek(12288); h = f.read(256)
hs = struct.unpack_from("<I", h, 8)[0]
po, pn, pe = struct.unpack_from("<III", h, 80)
eo, en, ee = struct.unpack_from("<III", h, 92)
b = 12288 + hs; f.seek(b + eo)
ex = [struct.unpack_from("<QIQI", f.read(ee), 0) for _ in range(en)]
f.seek(b + po); ps = {}
for _ in range(pn):
    p = f.read(pe); n = p[:36].split(b"\0", 1)[0].decode()
    fi, ne = struct.unpack_from("<II", p, 40); ps[n] = ex[fi:fi + ne]
ns, _, ss, _ = ps["vendor_dlkm_a"][0]
os.makedirs("/mnt/android/vendor_dlkm_a", exist_ok=True)
if not os.path.ismount("/mnt/android/vendor_dlkm_a"):
    subprocess.run(["mount", "-o", f"ro,loop,offset={ss*512},sizelimit={ns*512}",
                    "/dev/block/by-name/super", "/mnt/android/vendor_dlkm_a"], check=True)
PY
fi

VD="/mnt/android/vendor_dlkm_a/lib/modules"
load_vd() {
    local m="$1"
    local k="${m//-/_}"
    grep -q "^${k} " /proc/modules && return 0
    if [ -f "$VD/$m.ko" ]; then
        if insmod "$VD/$m.ko" 2>/dev/null; then
            K "loaded $m"
        else
            K "WARN: failed to load $m"
        fi
    fi
}

# 1. Sensors stack
for m in mtk-dvfsrc-helper scp sensorHub hwmon accel_common accelhub alsps_common alspshub gyro_common gyrohub fusion situation step_counter stepsignhub sensor_list sensor_probe; do
    load_vd "$m"
done
grep -q "^tb330fu_iio " /proc/modules || insmod /usr/lib/tb330fu/modules/tb330fu_iio.ko || true

# 2. Camera ISP + MDP + GenieZone (mdp_drv_mt6768 MUST load before camera_isp_4_t!)
for m in gz_trusty_mod gz_ipc_mod gz_tz_system iommu_gz trusted_mem mtk_sec_heap cmdq-sec-drv mdp_drv_mt6768 \
         archcounter_timesync ccu_isp4 cam_qos_4 camera_mem imgsensor_isp4_t camera_eeprom_isp4_t \
         mtk_bp_thl mtk-pwm flashlight flashlights-aw3641e camera_isp_4_t camera_dpe_isp40 camera_fdvt_isp40; do
    load_vd "$m"
done

# 3. V4L2 loopback devices
if ! grep -q "^v4l2loopback " /proc/modules; then
    insmod /usr/lib/tb330fu/modules/v4l2loopback-tb330fu.ko devices=2 video_nr=10,11 max_buffers=4 max_openers=3 || true
fi
[ -e /dev/video10 ] && ln -sf /dev/video10 /dev/video-rear
[ -e /dev/video11 ] && ln -sf /dev/video11 /dev/video-front
if [ -x /usr/bin/v4l2-ctl ]; then
    for d in /dev/video10 /dev/video11; do
        v4l2-ctl -d "$d" --set-ctrl=keep_format=0 >/dev/null 2>&1 || true
        v4l2-ctl -d "$d" --set-fmt-video-out=width=1920,height=1080,pixelformat=YU12 --set-parm=30 >/dev/null 2>&1 || true
        v4l2-ctl -d "$d" --set-ctrl=keep_format=1 >/dev/null 2>&1 || true
    done
fi

# 4. Safe /proc/ged metadata shim for gralloc/allocator-V2 & cameras
if ! grep -q "^tb330xu_ged_ge " /proc/modules && [ -f /usr/lib/tb330fu/modules/tb330xu_ged_ge.ko ]; then
    insmod /usr/lib/tb330fu/modules/tb330xu_ged_ge.ko || true
fi
# 5. Standard /sys/class/backlight bridge for GNOME brightness slider
if ! grep -q "^tb330xu_backlight " /proc/modules && [ -f /usr/lib/tb330fu/modules/tb330xu_backlight.ko ]; then
    insmod /usr/lib/tb330fu/modules/tb330xu_backlight.ko || true
fi
exit 0
