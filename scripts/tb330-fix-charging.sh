#!/usr/bin/env bash
# Standalone Fast Charging / USB-PD Patch for Lenovo Tab M11 (TB330XU LTE & TB330FU Wi-Fi)
#
# Problem:
#   Without MediaTek's charging framework modules loaded, sc8989x_charger stays
#   capped at its safe minimum (100 mA input / 60 mA charge), so the tablet
#   barely charges or discharges while plugged in.
#
# Fix:
#   1. Extracts the 6 stock charger modules directly from the device's own
#      read-only vendor_boot partition (vendor_ramdisk00):
#        - adapter_class.ko
#        - mtk_charger_algorithm_class.ko
#        - mtk_pd_adapter.ko
#        - mtk_chg_type_det.ko
#        - mtk_charger_framework.ko
#        - mtk_pd_charging.ko
#   2. Installs them to /usr/lib/tb330fu/modules/
#   3. Creates & enables tb330xu-charger.service (waits for sc8989x_charger and
#      tcpci_late_sync before loading so it never races tb330fu-otg.service)
#   4. Starts the service immediately (raises limits to 2.0 A / 3.48 A + USB-PD 9V/15W)
#
# Usage on the tablet:
#   curl -fsSL https://raw.githubusercontent.com/teemofoxters/tb330xu-ubuntu/main/scripts/tb330-fix-charging.sh | sudo bash
set -euo pipefail

[ "$(id -u)" -eq 0 ] || { echo "Run as root (use sudo)"; exit 1; }

MODDIR=/usr/lib/tb330fu/modules
MODS=(
    adapter_class
    mtk_charger_algorithm_class
    mtk_pd_adapter
    mtk_chg_type_det
    mtk_charger_framework
    mtk_pd_charging
)

mkdir -p "$MODDIR"

# 1. Ensure lz4 and cpio are available if we need to extract any missing .ko
NEED_EXTRACT=0
for m in "${MODS[@]}"; do
    [ -f "$MODDIR/$m.ko" ] || NEED_EXTRACT=1
done

if [ "$NEED_EXTRACT" -eq 1 ]; then
    if ! command -v lz4 >/dev/null 2>&1 || ! command -v cpio >/dev/null 2>&1; then
        echo "=== Installing lz4 and cpio ==="
        apt-get update -qq
        DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends lz4 cpio
    fi

    VBOOT=""
    for cand in /dev/block/by-name/vendor_boot_a /dev/block/by-name/vendor_boot_b /dev/block/by-name/vendor_boot; do
        if [ -e "$cand" ]; then
            VBOOT="$cand"
            break
        fi
    done
    [ -n "$VBOOT" ] || { echo "ERROR: vendor_boot partition not found under /dev/block/by-name/"; exit 1; }

    TMPDIR=$(mktemp -d)
    trap 'rm -rf "$TMPDIR"' EXIT

    echo "=== Extracting charger modules from $VBOOT (read-only) ==="
    (
        cd "$TMPDIR"
        dd if="$VBOOT" bs=4096 skip=1 status=none \
            | lz4 -dc 2>/dev/null \
            | cpio -idm --quiet \
                'lib/modules/adapter_class.ko' \
                'lib/modules/mtk_charger_algorithm_class.ko' \
                'lib/modules/mtk_pd_adapter.ko' \
                'lib/modules/mtk_chg_type_det.ko' \
                'lib/modules/mtk_charger_framework.ko' \
                'lib/modules/mtk_pd_charging.ko' 2>/dev/null || true
    )

    for m in "${MODS[@]}"; do
        if [ -f "$TMPDIR/lib/modules/$m.ko" ]; then
            cp "$TMPDIR/lib/modules/$m.ko" "$MODDIR/$m.ko"
            echo "  installed $MODDIR/$m.ko"
        elif [ ! -f "$MODDIR/$m.ko" ]; then
            echo "ERROR: failed to extract $m.ko from $VBOOT"
            exit 1
        fi
    done
else
    echo "=== All 6 charger modules already present in $MODDIR ==="
fi

echo "=== Installing tb330xu-charger.service ==="
cat > /etc/systemd/system/tb330xu-charger.service <<'EOF'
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
EOF

systemctl daemon-reload
systemctl enable tb330xu-charger.service
systemctl restart tb330xu-charger.service

echo "=== Waiting 12s for mtk_charger_framework first cycle ==="
sleep 12
grep -H . \
    /sys/class/power_supply/battery/status \
    /sys/class/power_supply/battery/current_now \
    /sys/class/power_supply/charger/voltage_now \
    /sys/class/power_supply/charger/input_current_limit \
    /sys/class/power_supply/charger/constant_charge_current 2>/dev/null || true

echo "DONE! Fast charging + USB-PD is active and enabled on boot."
