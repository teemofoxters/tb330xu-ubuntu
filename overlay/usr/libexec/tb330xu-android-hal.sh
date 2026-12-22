#!/bin/bash
set -euo pipefail

LOGDIR=/run/tb330-hal
mkdir -p "$LOGDIR" /run/tb330fu/rediska-genuine-area /dev/__properties__ /dev/socket /run/tb330fu-camera \
         /apex/com.android.runtime /apex/com.android.i18n /apex/com.android.vndk.v33 /usr/lib/tb330fu/apex \
         /linkerconfig /data/camera /data/vendor/camera /data/vendor/camera_dump /data/vendor/shading_otp /data/vendor/flash
chmod 0777 /data/camera /data/vendor/camera /data/vendor/camera_dump /data/vendor/shading_otp /data/vendor/flash

for _i in $(seq 1 30); do [ -d /mnt/android/system_a/system/lib64 ] && [ -d /mnt/android/vendor_a/lib64 ] && break; sleep 0.5; done
# 0. Load stock Android SELinux policy in PERMISSIVE mode (enforce=0)
if [ -d /sys/fs/selinux ] || mount -t selinuxfs selinuxfs /sys/fs/selinux 2>/dev/null; then
    mountpoint -q /sys/fs/selinux || mount -t selinuxfs selinuxfs /sys/fs/selinux 2>/dev/null || true
    if [ -r /mnt/android/vendor_a/etc/selinux/precompiled_sepolicy ] && [ ! -f /run/tb330-hal/sepolicy.loaded ]; then
        python3 -c 'open("/sys/fs/selinux/load","wb").write(open("/mnt/android/vendor_a/etc/selinux/precompiled_sepolicy","rb").read()); open("/sys/fs/selinux/enforce","w").write("0")' && touch /run/tb330-hal/sepolicy.loaded || true
    fi
    [ -w /sys/fs/selinux/enforce ] && echo 0 > /sys/fs/selinux/enforce 2>/dev/null || true
fi

# 1. Mount Android APEXes (runtime, i18n, vndk.v33)
for pair in "com.android.runtime:/mnt/android/system_a/system/apex/com.android.runtime.apex" \
            "com.android.i18n:/mnt/android/system_a/system/apex/com.android.i18n.apex" \
            "com.android.vndk.v33:/mnt/android/system_a/system/system_ext/apex/com.android.vndk.v33.apex"; do
    a="${pair%%:*}"; src="${pair#*:}"
    if [ ! -f "/usr/lib/tb330fu/apex/$a.img" ] && [ -f "$src" ]; then
        python3 -c "import zipfile; z=zipfile.ZipFile('$src'); open('/usr/lib/tb330fu/apex/$a.img','wb').write(z.read('apex_payload.img'))"
    fi
    if [ -f "/usr/lib/tb330fu/apex/$a.img" ]; then
        mountpoint -q "/apex/$a" || mount -o ro,loop "/usr/lib/tb330fu/apex/$a.img" "/apex/$a"
    fi
done

# Bind-mount /system/lib64 and /vendor subdirs so linkerconfig realpath checks pass
if [ -L /system/lib64 ]; then rm -f /system/lib64; mkdir -p /system/lib64; fi
mountpoint -q /system/lib64 || mount --bind /mnt/android/system_a/system/lib64 /system/lib64
for d in etc framework system_ext; do
    [ -e "/system/$d" ] || [ ! -e "/mnt/android/system_a/system/$d" ] || ln -s "/mnt/android/system_a/system/$d" "/system/$d"
done
[ -e /system_ext ] || ln -s /mnt/android/system_a/system/system_ext /system_ext
for d in bin etc lib lib64 odm overlay; do
    if [ -L "/vendor/$d" ]; then rm -f "/vendor/$d"; mkdir -p "/vendor/$d"; fi
    mkdir -p "/vendor/$d"
    mountpoint -q "/vendor/$d" || mount --bind "/mnt/android/vendor_a/$d" "/vendor/$d"
done

# 2. Generate /linkerconfig/ld.config.txt with i18n/runtime in system search path
LINKER=/apex/com.android.runtime/bin/linker64
env ANDROID_ROOT=/system LD_LIBRARY_PATH=/system/lib64:/apex/com.android.runtime/lib64 \
    "$LINKER" /apex/com.android.runtime/bin/linkerconfig --target /linkerconfig >/dev/null 2>&1 || true
sed -i 's|namespace.system.search.paths = /system/${LIB}|namespace.system.search.paths = /system/${LIB}:/apex/com.android.i18n/${LIB}:/apex/com.android.runtime/${LIB}|g' /linkerconfig/ld.config.txt

# 3. Mount binderfs and create binder, hwbinder, vndbinder
mkdir -p /dev/binderfs
mountpoint -q /dev/binderfs || mount -t binder binder /dev/binderfs
python3 - <<'PY'
import fcntl, os
BINDER_CTL_ADD = 0xc1046201
fd = os.open("/dev/binderfs/binder-control", os.O_RDONLY)
for name in ("binder", "hwbinder", "vndbinder"):
    p = f"/dev/binderfs/{name}"
    if not os.path.exists(p):
        buf = bytearray(260)
        buf[:len(name)] = name.encode()
        try:
            fcntl.ioctl(fd, BINDER_CTL_ADD, buf)
        except FileExistsError:
            pass
    os.chmod(p, 0o666)
    link = f"/dev/{name}"
    if not os.path.exists(link):
        os.symlink(p, link)
os.close(fd)
PY

AENV=(
    ANDROID_ROOT=/system
    ANDROID_DATA=/run/tb330-hal/data
    ANDROID_RUNTIME_ROOT=/apex/com.android.runtime
)
SENV=(
    "${AENV[@]}"
    LD_LIBRARY_PATH=/system/lib64:/system_ext/lib64:/vendor/lib64:/vendor/lib64/hw:/apex/com.android.runtime/lib64:/apex/com.android.i18n/lib64
)
mkdir -p /run/tb330-hal/data

if [ ! -f /usr/lib/tb330fu/rediska/property_info ]; then
    env "${SENV[@]}" /usr/local/libexec/rediska-property-info-gen /usr/lib/tb330fu/rediska/property_info \
        /mnt/android/system_a/system/etc/selinux/plat_property_contexts \
        /mnt/android/vendor_a/etc/selinux/vendor_property_contexts
fi

for pat in '[s]ervicemanager' '[h]wservicemanager' '[v]ndservicemanager' '[a]llocator-V2' '[h]idl.allocator' '[s]ensors-service.multihal' '[c]amerahalserver' '[t]b330fu-sensor-iio-producer' '[t]b330fu-camera-daemon'; do
    pkill -9 -f "$pat" 2>/dev/null || true
done
systemctl stop tb330xu-rediska-prop.service 2>/dev/null || true
sleep 0.4

mountpoint -q /dev/__properties__ || mount --bind /run/tb330fu/rediska-genuine-area /dev/__properties__
rm -f /dev/__properties__/properties_serial /dev/__properties__/property_info /dev/socket/property_service
find /dev/__properties__ -maxdepth 1 -type f -name 'u:*' -delete 2>/dev/null || true
cp /usr/lib/tb330fu/rediska/property_info /dev/__properties__/property_info

SEED=/run/tb330-hal/props.seed
{
    grep -hE '^[a-zA-Z0-9._-]+=' /mnt/android/system_a/system/build.prop /mnt/android/vendor_a/build.prop 2>/dev/null || true
    echo "sys.boot_completed=1"
    echo "dev.bootcomplete=1"
    echo "vendor.all.modules.ready=1"
    echo "vendor.connsys.driver.ready=yes"
    echo "ro.hardware.sensors=tb330"
    echo "ro.hardware.gralloc=mt6768"
} > "$SEED"

systemctl start tb330xu-rediska-prop.service
sleep 0.5

# 4. Start Binder service managers (all via linkerconfig!)
env "${AENV[@]}" "$LINKER" /mnt/android/system_a/system/bin/servicemanager >"$LOGDIR/servicemanager.log" 2>&1 &
env "${AENV[@]}" "$LINKER" /system_ext/bin/hwservicemanager >"$LOGDIR/hwservicemanager.log" 2>&1 &
[ -x /vendor/bin/vndservicemanager ] && env "${AENV[@]}" "$LINKER" /vendor/bin/vndservicemanager /dev/vndbinder >"$LOGDIR/vndservicemanager.log" 2>&1 &
sleep 1

# 5. Start HIDL + AIDL Graphics Allocators
[ -x /system_ext/bin/hw/android.hidl.allocator@1.0-service ] && env "${AENV[@]}" "$LINKER" /system_ext/bin/hw/android.hidl.allocator@1.0-service >"$LOGDIR/hidl-alloc.log" 2>&1 &
[ -x /vendor/bin/hw/android.hardware.graphics.allocator-V2-service-mediatek ] && env "${AENV[@]}" "$LINKER" /vendor/bin/hw/android.hardware.graphics.allocator-V2-service-mediatek >"$LOGDIR/allocator.log" 2>&1 &
sleep 1

# 6. Start Sensors HAL + IIO producer
if [ -e /dev/m_acc_misc ] || [ -e /dev/scp ]; then
    chmod 0666 /dev/m_* /dev/nanohub* /dev/scp 2>/dev/null || true
    if [ -x /vendor/bin/hw/android.hardware.sensors-service.multihal ]; then
        env "${AENV[@]}" "$LINKER" /vendor/bin/hw/android.hardware.sensors-service.multihal >"$LOGDIR/sensors-hal.log" 2>&1 &
        sleep 2
        if [ -c /dev/tb330fu-sensor-feed ]; then
            env "${SENV[@]}" "$LINKER" /usr/local/libexec/tb330fu-sensor-iio-producer >"$LOGDIR/sensor-producer.log" 2>&1 &
            systemctl restart iio-sensor-proxy 2>/dev/null || true
        fi
    fi
fi

# 7. Start Camera HAL + Camera3-to-V4L2 daemon
if [ -e /dev/camera-isp ]; then
    chmod 0666 /dev/camera-isp /dev/kd_camera_hw /dev/camera-dpe /dev/camera-fdvt /dev/camera-mem /dev/ccu /dev/mtk_mdp /dev/flashlight /dev/dma_heap/* /dev/video10 /dev/video11 2>/dev/null || true
    if [ -x /vendor/bin/hw/camerahalserver ]; then
        env "${AENV[@]}" "$LINKER" /vendor/bin/hw/camerahalserver >"$LOGDIR/camerahalserver.log" 2>&1 &
        sleep 4
        if [ -e /dev/video-rear ]; then
            env "${SENV[@]}" "$LINKER" /usr/local/lib/tb330fu/tb330fu-camera-daemon >"$LOGDIR/camera-daemon.log" 2>&1 &
        fi
    fi
fi

echo "TB330XU_ANDROID_HAL_STARTED"
