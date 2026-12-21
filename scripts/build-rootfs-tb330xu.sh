#!/bin/bash
# Build complete Ubuntu 24.04 arm64 GNOME rootfs for Lenovo Tab M11 LTE (TB330XU).
# Run inside the tb330xu-builder Docker container (--privileged).
#
# Includes all TB330XU live bring-up fixes:
#   - Extracts vendor firmware (vendor.img) and all vendor/system kernel modules
#     from vendor_dlkm.img, system_dlkm.img, and vendor_boot-debug.img (vr00)
#   - Compiles remaining 4 out-of-tree modules (shot, peek, spmstub, ppmtemp)
#   - Adds ubuntu user to the 'render' group (fixes /dev/dri/renderD128 access for Mali-G52 Panfrost!)
#   - Enables Novatek NT36523N touchscreen (NVTCapacitiveTouchScreen) in tb330fu-touchd & udev
#   - Installs tb330xu-stylus-fix.service + 91-lenovo-stylus.rules for Lenovo Tab Pen
#   - Switches GNOME session locale from zh_CN.UTF-8 to en_US.UTF-8
#   - Packs both raw ext4 and Android sparse image (rootfs_tb330xu.simg) for fastboot
set -euo pipefail

export TB_WORK="${TB_WORK:-/work/build_work}"
export TB_ROOTFS_WORK="${TB_ROOTFS_WORK:-/tmp/tb330xu-rootfs}"
export TB_FIRMWARE="${TB_FIRMWARE:-/work/stock_xu}"
export TB_DIST="${TB_DIST:-/work/dist_xu}"
export TB_ROOT_LABEL="${TB_ROOT_LABEL:-TB330XU_UBUNTU}"
export TB_ROOT_UUID="${TB_ROOT_UUID:-7292ba20-d80a-45be-8002-000000000024}"
export TB_USER="${TB_USER:-ubuntu}"
export TB_PASSWORD="${TB_PASSWORD:-ubuntu}"
export TB_TZ="${TB_TZ:-UTC}"

PORT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd /work/tb330fu-ubuntu

VEXT="$TB_WORK/vendor_extract"
rm -rf "$VEXT"
mkdir -p "$VEXT/vendor" "$VEXT/vendor_dlkm" "$VEXT/system_dlkm" "$VEXT/vr00" "$TB_DIST/modules"

extract_img() {
    local img="$1" out="$2" raw="$VEXT/$(basename "$img").raw"
    echo "== Extracting $img -> $out =="
    if xxd -p -l 4 "$img" | grep -qi "3aff26ed"; then
        simg2img "$img" "$raw"
    else
        cp "$img" "$raw"
    fi
    local ftype
    ftype=$(file -b "$raw")
    if echo "$ftype" | grep -qi "EROFS"; then
        fsck.erofs --extract="$out" --overwrite "$raw"
    elif echo "$ftype" | grep -qi "ext[234]"; then
        debugfs -R "rdump / $out" "$raw" >/dev/null
    else
        echo "ERROR: unsupported image format for $img: $ftype" >&2
        exit 1
    fi
    rm -f "$raw"
}

extract_img "$TB_FIRMWARE/vendor_dlkm.img" "$VEXT/vendor_dlkm"
extract_img "$TB_FIRMWARE/system_dlkm.img" "$VEXT/system_dlkm"
extract_img "$TB_FIRMWARE/vendor.img" "$VEXT/vendor"

# Also unpack vendor_ramdisk00 from vendor_boot-debug.img for keys/cpufreq/pmic modules
python3 third_party/mkbootimg/unpack_bootimg.py \
    --boot_img "$TB_FIRMWARE/vendor_boot-debug.img" --out "$VEXT/vb_unpack" >/dev/null
(cd "$VEXT/vr00" && lz4 -dc "$VEXT/vb_unpack/vendor_ramdisk00" 2>/dev/null | cpio -idm --quiet 2>/dev/null)

# Merge all .ko sources into a unified lookup directory for collect-vendor-files.sh
ALL_KO="$VEXT/all_modules"
mkdir -p "$ALL_KO"
find "$VEXT/vr00" "$VEXT/system_dlkm" "$VEXT/vendor_dlkm" -name "*.ko" -exec cp -n {} "$ALL_KO/" \;

DLKM_MODS=$(find "$VEXT/vendor_dlkm" -type d -name "modules" | head -1)
FW_DIR="$VEXT/vendor/firmware"

# Build remaining 4 out-of-tree modules (using TB330XU spmstub with modem-audio stubs)
cp "$PORT_DIR/patches/tb330fu_spmstub.c" kernel-modules/spmstub/tb330fu_spmstub.c
export TB_VENDOR_MODULES="$DLKM_MODS"
scripts/build-modules.sh shot peek spmstub ppmtemp
python3 scripts/patch-crc.py \
    "$TB_WORK/modules/tb330fu_spmstub.ko" \
    "$TB_WORK/modules/tb330fu_spmstub.ko.xu" \
    "$DLKM_MODS/snd-soc-mtk-common.ko" \
    get_md_resv_mem_info get_smem_phy_start_addr
mv "$TB_WORK/modules/tb330fu_spmstub.ko.xu" "$TB_WORK/modules/tb330fu_spmstub.ko"
cp "$TB_WORK/modules/"*.ko "$TB_WORK/modules/SHA256SUMS" "$TB_DIST/modules/"

# Fix upstream set -u bug on optional 4th argument in collect-vendor-files.sh
sed -i 's/\$4/\${4:-}/g' rootfs/collect-vendor-files.sh
rootfs/collect-vendor-files.sh "$FW_DIR" "$ALL_KO"

# Add mtk-btcvsd.ko BEFORE mt6768-mt6358.ko (prevents -517 deferred_probe UAF)
cp "$ALL_KO/mtk-btcvsd.ko" "$TB_ROOTFS_WORK/vendor-files/audio/"
sed -i '/^mt6768-mt6358$/i mtk-btcvsd' "$TB_ROOTFS_WORK/vendor-files/audio/order.txt"

# Build Ubuntu 24.04 rootfs tree
rm -rf "$TB_ROOTFS_WORK/tree"
rootfs/build-rootfs.sh

R="$TB_ROOTFS_WORK/tree"

# Apply TB330XU live-verified fixes
echo "LANG=en_US.UTF-8" > "$R/etc/default/locale"
echo "tb330xu" > "$R/etc/hostname"
sed -i 's/LANG=zh_CN.UTF-8/LANG=en_US.UTF-8/' "$R/etc/systemd/system/tb330fu-gnome.service"

# 1. CRITICAL GPU fix: add ubuntu to 'render' group so Wayland/GNOME can open /dev/dri/renderD128 (Mali-G52 Panfrost)
chroot "$R" /usr/sbin/usermod -aG render,video "$TB_USER"

# 2. Support BOTH Himax HX83102J (himax-touchscreen) and Novatek NT36523N (NVTCapacitiveTouchScreen)
python3 -c '
p=open("'"$R"'/usr/local/sbin/tb330fu-touchd").read()
p=p.replace("if \x27Name=\"himax-touchscreen\"\x27 in block:", "if \x27Name=\"himax-touchscreen\"\x27 in block or \x27Name=\"NVTCapacitiveTouchScreen\"\x27 in block:")
open("'"$R"'/usr/local/sbin/tb330fu-touchd","w").write(p)
'
echo 'SUBSYSTEM=="input", KERNEL=="event*", ATTRS{name}=="NVTCapacitiveTouchScreen", ENV{ID_SEAT}="seat-tb330fu-raw", ENV{ID_INPUT_MOUSE}="", ENV{ID_INPUT_KEY}="", ENV{ID_INPUT_KEYBOARD}=""' >> "$R/etc/udev/rules.d/90-tb330fu-touch.rules"

# 3. Lenovo Tab Pen stylus fix + PipeWire 4-speaker ALSA sink + screen-off powersave + Rotate Screen
cp -a "$PORT_DIR/overlay/." "$R/"
chmod 0755 "$R/usr/local/sbin/tb330xu-stylus-fix" "$R/usr/local/sbin/tb330xu-powersave" "$R/usr/local/bin/tb330xu-rotate"
systemctl --root="$R" enable tb330xu-stylus-fix.service tb330xu-powersave.service

# 3b. Full MediaTek charging framework + USB-PD fast charge (fixes 100mA/60mA cap on sc8989x)
mkdir -p "$R/usr/lib/tb330fu/modules"
for m in adapter_class mtk_charger_algorithm_class mtk_pd_adapter mtk_chg_type_det mtk_charger_framework mtk_pd_charging; do
    [ -f "$ALL_KO/$m.ko" ] && cp -n "$ALL_KO/$m.ko" "$R/usr/lib/tb330fu/modules/"
done
cat > "$R/etc/systemd/system/tb330xu-charger.service" <<'CEOF'
[Unit]
Description=TB330XU/TB330FU MediaTek Charging Framework + USB-PD Fast Charge
After=tb330fu-otg.service
Wants=tb330fu-otg.service

[Service]
Type=oneshot
RemainAfterExit=yes
ExecStart=/bin/sh -c 'i=0; while [ $i -lt 60 ]; do grep -q "^sc8989x_charger " /proc/modules && grep -q "^tcpci_late_sync " /proc/modules && break; sleep 1; i=$((i+1)); done; for m in adapter_class mtk_charger_algorithm_class mtk_pd_adapter mtk_chg_type_det mtk_charger_framework mtk_pd_charging; do grep -q "^$m " /proc/modules || /sbin/insmod "/usr/lib/tb330fu/modules/$m.ko" || true; done'

[Install]
WantedBy=multi-user.target
CEOF
systemctl --root="$R" enable tb330xu-charger.service

# 4. Enable 4x AW883xx audio bring-up & PipeWire/ALSA packages
chroot "$R" /usr/bin/env DEBIAN_FRONTEND=noninteractive apt-get update
chroot "$R" /usr/bin/env DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
    alsa-utils pipewire pipewire-pulse wireplumber pipewire-alsa
chroot "$R" apt-get clean
sed -i 's|devices/1100f000\.i2c|devices/1100f000.i2c/driver|g' "$R/usr/libexec/tb330fu-audio.sh"
sed -i 's/if \[ -f "\$MARK" \]; then/if false; then/' "$R/usr/libexec/tb330fu-audio.sh"
sed -i 's/ins "\$M\/tb330fu_spmstub.ko"/sleep 3; ins "\$M\/tb330fu_spmstub.ko"/' "$R/usr/libexec/tb330fu-audio.sh"
sed -i 's/^exit 0$//' "$R/usr/libexec/tb330fu-audio.sh"
cat >> "$R/usr/libexec/tb330fu-audio.sh" <<'AEOF'

# TB330XU: route DL1 (Playback_1) -> I2S1 -> 4x AW883xx smart speakers
amixer -c 0 sset 'I2S1_CH1 DL1_CH1' on >/dev/null 2>&1 || true
amixer -c 0 sset 'I2S1_CH2 DL1_CH2' on >/dev/null 2>&1 || true
amixer -c 0 sset 'Ext_Speaker_Amp' on >/dev/null 2>&1 || true
for i in 0 1 2 3; do
    amixer -c 0 sset "aw_dev_${i}_switch" Enable >/dev/null 2>&1 || true
done

# TB330XU: enable built-in microphone (MT6358 AIN0 -> UL1 Capture_1 hw:0,4)
amixer -c 0 sset 'Mic Type Mux' 'DCC' >/dev/null 2>&1 || true
amixer -c 0 sset 'PGA L Mux' 'AIN0' >/dev/null 2>&1 || true
amixer -c 0 sset 'PGA R Mux' 'AIN0' >/dev/null 2>&1 || true
amixer -c 0 sset 'ADC L Mux' 'Left Preamplifier' >/dev/null 2>&1 || true
amixer -c 0 sset 'ADC R Mux' 'Right Preamplifier' >/dev/null 2>&1 || true
amixer -c 0 cset name='PGA1 Volume' 4 >/dev/null 2>&1 || true
amixer -c 0 cset name='PGA2 Volume' 4 >/dev/null 2>&1 || true
amixer -c 0 sset 'UL1_CH1 ADDA_UL_CH1' on >/dev/null 2>&1 || true
amixer -c 0 sset 'UL1_CH2 ADDA_UL_CH2' on >/dev/null 2>&1 || true
runuser -u ubuntu -- env XDG_RUNTIME_DIR=/run/user/1000 systemctl --user restart pipewire pipewire-pulse wireplumber >/dev/null 2>&1 || true
exit 0
AEOF
systemctl --root="$R" enable tb330fu-audio.service

# Pack ext4 + Android sparse image for fastboot
rootfs/make-image.sh
mv "$TB_DIST/rootfs.ext4" "$TB_DIST/rootfs_tb330xu.ext4"
mv "$TB_DIST/rootfs.ext4.sha256" "$TB_DIST/rootfs_tb330xu.ext4.sha256"
img2simg "$TB_DIST/rootfs_tb330xu.ext4" "$TB_DIST/rootfs_tb330xu.simg"
(cd "$TB_DIST" && sha256sum rootfs_tb330xu.simg > rootfs_tb330xu.simg.sha256)
echo "ALL DONE: $TB_DIST/rootfs_tb330xu.ext4 & $TB_DIST/rootfs_tb330xu.simg"
