#!/bin/bash
# Verified post-install patch script for Lenovo Tab M11 Wi-Fi (TB330FU) running Ubuntu 24.04 GNOME.
# Applies all TB330FU fixes verified on real hardware:
#   1. Dual touchscreen support (Himax HX83102J + Novatek NT36523N)
#   2. Lenovo Tab Pen 1:1 stylus proxy (tb330xu-stylusd)
#   3. Quad AW883xx speaker + MT6358 microphone ALSA routing
#   4. Native GNOME 46 lock screen via gdm3 (works with CONFIG_VT=n)
#   5. Flathub / Flatpak (GKI bwrap wrapper) + AppImage (libfuse2t64)
#
# Run on the tablet as root: sudo bash tb330fu-postinstall.sh
set -euo pipefail

RAW="https://raw.githubusercontent.com/teemofoxters/tb330xu-ubuntu/main"

echo "=== 1. Dual touchscreen (Himax + Novatek) ==="
cat > /etc/udev/rules.d/90-tb330fu-touch.rules <<'EOF'
SUBSYSTEM=="input", KERNEL=="event*", ATTRS{name}=="himax-touchscreen", ENV{ID_SEAT}="seat-tb330fu-raw", ENV{ID_INPUT_MOUSE}="", ENV{ID_INPUT_KEY}="", ENV{ID_INPUT_KEYBOARD}=""
SUBSYSTEM=="input", KERNEL=="event*", ATTRS{name}=="NVTCapacitiveTouchScreen", ENV{ID_SEAT}="seat-tb330fu-raw", ENV{ID_INPUT_MOUSE}="", ENV{ID_INPUT_KEY}="", ENV{ID_INPUT_KEYBOARD}=""
EOF
if [ -f /usr/local/sbin/tb330fu-touchd ]; then
    python3 - <<'PY'
p = "/usr/local/sbin/tb330fu-touchd"
s = open(p).read()
want = 'if \'Name="himax-touchscreen"\' in block or \'Name="NVTCapacitiveTouchScreen"\' in block:'
for old in (
    'if \'Name="himax-touchscreen"\' in block:',
    'if \'Name="NVTCapacitiveTouchScreen"\' in block:',
):
    s = s.replace(old, want)
open(p, "w").write(s)
PY
fi
if [ -f /etc/systemd/system/tb330fu-touchd.service ]; then
    sed -i '/^PartOf=/d' /etc/systemd/system/tb330fu-touchd.service
fi

echo "=== 2. Lenovo Tab Pen 1:1 stylus proxy (tb330xu-stylusd) ==="
curl -fsSL "$RAW/overlay/usr/local/sbin/tb330xu-stylusd" -o /usr/local/sbin/tb330xu-stylusd
chmod 755 /usr/local/sbin/tb330xu-stylusd
curl -fsSL "$RAW/overlay/etc/systemd/system/tb330xu-stylusd.service" -o /etc/systemd/system/tb330xu-stylusd.service
curl -fsSL "$RAW/overlay/etc/udev/rules.d/91-lenovo-stylus.rules" -o /etc/udev/rules.d/91-lenovo-stylus.rules
udevadm control --reload-rules

echo "=== 3. Quad AW883xx speakers + MT6358 mic routing ==="
rm -f /var/lib/tb330fu/audio-started
sed -i 's/if \[ -f "\$MARK" \]; then/if false; then/' /usr/libexec/tb330fu-audio.sh 2>/dev/null || true
if [ -f /usr/libexec/tb330fu-audio.sh ] && ! grep -q "aw_dev_0_switch" /usr/libexec/tb330fu-audio.sh; then
    sed -i 's/^exit 0$//' /usr/libexec/tb330fu-audio.sh
    cat >> /usr/libexec/tb330fu-audio.sh <<'EOF'

# Route DL1 -> I2S1 -> 4x AW883xx speakers & MT6358 AIN0 mic -> UL1
amixer -c 0 sset 'I2S1_CH1 DL1_CH1' on >/dev/null 2>&1 || true
amixer -c 0 sset 'I2S1_CH2 DL1_CH2' on >/dev/null 2>&1 || true
amixer -c 0 sset 'Ext_Speaker_Amp' on >/dev/null 2>&1 || true
for i in 0 1 2 3; do
    amixer -c 0 sset "aw_dev_${i}_switch" Enable >/dev/null 2>&1 || true
done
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
EOF
fi
mkdir -p /etc/pipewire/pipewire.conf.d
curl -fsSL "$RAW/overlay/etc/pipewire/pipewire.conf.d/20-tb330xu-mic-dsp.conf" -o /etc/pipewire/pipewire.conf.d/20-tb330xu-mic-dsp.conf

echo "=== 4. Native GNOME 46 lock screen (gdm3 without CONFIG_VT) ==="
DEBIAN_FRONTEND=noninteractive apt-get update -qq
DEBIAN_FRONTEND=noninteractive apt-get install -y gdm3 flatpak gnome-software-plugin-flatpak xdg-desktop-portal-gnome libfuse2t64
usermod -aG render,video gdm
mkdir -p /etc/systemd/system/gdm3.service.d
cat > /etc/systemd/system/gdm3.service.d/tb330xu.conf <<'EOF'
[Unit]
After=tb330fu-gpu.service tb330fu-touchd.service tb330xu-stylusd.service
Wants=tb330fu-gpu.service tb330fu-touchd.service tb330xu-stylusd.service
EOF
cat > /etc/gdm3/custom.conf <<'EOF'
[daemon]
WaylandEnable=true
AutomaticLoginEnable=true
AutomaticLogin=ubuntu
EOF
cat > /usr/local/bin/tb330-lock-on-boot <<'EOF'
#!/bin/sh
i=0
while [ $i -lt 75 ]; do
    if dbus-send --session --print-reply --dest=org.gnome.ScreenSaver /org/gnome/ScreenSaver org.gnome.ScreenSaver.Lock >/dev/null 2>&1; then
        exit 0
    fi
    sleep 0.2
    i=$((i + 1))
done
EOF
chmod +x /usr/local/bin/tb330-lock-on-boot
cat > /etc/xdg/autostart/tb330-lock-on-boot.desktop <<'EOF'
[Desktop Entry]
Type=Application
Name=Lock Screen on Boot
Exec=/usr/local/bin/tb330-lock-on-boot
OnlyShowIn=GNOME;
X-GNOME-Autostart-Phase=Application
EOF
# Re-enable GNOME lock screen (disabled by default in upstream rootfs gsettings)
mkdir -p /etc/dconf/profile /etc/dconf/db/local.d
cat > /etc/dconf/profile/user <<'EOF'
user-db:user
system-db:local
EOF
cat > /etc/dconf/db/local.d/01-tb330-lockscreen <<'EOF'
[org/gnome/desktop/lockdown]
disable-lock-screen=false

[org/gnome/desktop/screensaver]
lock-enabled=true
EOF
dconf update 2>/dev/null || true
if [ -S /run/user/1000/bus ]; then
    sudo -u ubuntu env XDG_RUNTIME_DIR=/run/user/1000 DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/1000/bus \
        gsettings set org.gnome.desktop.lockdown disable-lock-screen false 2>/dev/null || true
    sudo -u ubuntu env XDG_RUNTIME_DIR=/run/user/1000 DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/1000/bus \
        gsettings set org.gnome.desktop.screensaver lock-enabled true 2>/dev/null || true
fi

echo "=== 5. Fast charging / USB-PD (MediaTek charging framework) ==="
curl -fsSL "$RAW/scripts/tb330-fix-charging.sh" | bash || true

echo "=== 6. Flathub + GKI bwrap wrapper ==="
flatpak remote-add --if-not-exists flathub https://dl.flathub.org/repo/flathub.flatpakrepo
[ -f /usr/bin/bwrap.real ] || mv /usr/bin/bwrap /usr/bin/bwrap.real
chmod 4755 /usr/bin/bwrap.real
curl -fsSL "$RAW/scripts/bwrap-gki-wrapper.py" -o /usr/bin/bwrap
chmod 755 /usr/bin/bwrap

udevadm control --reload-rules && udevadm trigger --subsystem-match=input
systemctl daemon-reload
systemctl disable tb330fu-gnome.service 2>/dev/null || true
systemctl enable gdm3.service tb330fu-touchd.service tb330xu-stylusd.service tb330fu-audio.service
systemctl restart tb330fu-touchd.service 2>/dev/null || true
echo "DONE! Rebooting is recommended (sudo reboot)."
