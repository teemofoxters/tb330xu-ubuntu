#!/usr/bin/env bash
# Installer for TeOS Store — native GTK4 + Libadwaita ARM64 App Store
# Backends: Flathub (--user), FlatPark (--user, including AyuGram), APT (arm64).
#
# Usage on the tablet:
#   curl -fsSL https://raw.githubusercontent.com/teemofoxters/tb330xu-ubuntu/main/scripts/install-teos-store.sh | sudo bash
set -euo pipefail

[ "$(id -u)" -eq 0 ] || { echo "Run as root (use sudo)"; exit 1; }

RAW="https://raw.githubusercontent.com/teemofoxters/tb330xu-ubuntu/main"
TARGET_USER="${SUDO_USER:-ubuntu}"
id "$TARGET_USER" >/dev/null 2>&1 || TARGET_USER="ubuntu"

echo "=== 1. Checking dependencies (python3-gi, GTK4, Libadwaita, flatpak) ==="
MISSING=()
dpkg -s python3-gi >/dev/null 2>&1 || MISSING+=(python3-gi)
dpkg -s gir1.2-gtk-4.0 >/dev/null 2>&1 || MISSING+=(gir1.2-gtk-4.0)
dpkg -s gir1.2-adw-1 >/dev/null 2>&1 || MISSING+=(gir1.2-adw-1)
dpkg -s flatpak >/dev/null 2>&1 || MISSING+=(flatpak)

if [ "${#MISSING[@]}" -gt 0 ]; then
    echo "Installing: ${MISSING[*]}"
    apt-get update -qq
    DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends "${MISSING[@]}"
fi

echo "=== 2. Installing /usr/local/bin/teos-store ==="
curl -fsSL "$RAW/scripts/teos-store.py" -o /usr/local/bin/teos-store
chmod 755 /usr/local/bin/teos-store

echo "=== 3. Installing icon and desktop entry ==="
mkdir -p /usr/share/icons/hicolor/scalable/apps
cat > /usr/share/icons/hicolor/scalable/apps/teos-store.svg <<'EOF'
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 128 128" width="128" height="128">
  <defs>
    <linearGradient id="bg" x1="0" y1="0" x2="1" y2="1">
      <stop offset="0%" stop-color="#e2231a"/>
      <stop offset="100%" stop-color="#e95420"/>
    </linearGradient>
  </defs>
  <rect x="8" y="8" width="112" height="112" rx="26" fill="url(#bg)"/>
  <path d="M44 46v-8a20 20 0 0 1 40 0v8" fill="none" stroke="#ffffff" stroke-width="8" stroke-linecap="round"/>
  <rect x="28" y="44" width="72" height="58" rx="14" fill="#ffffff" fill-opacity="0.96"/>
  <text x="64" y="86" text-anchor="middle" font-family="DejaVu Sans, Arial, sans-serif" font-size="40" font-weight="800" fill="#e2231a">T</text>
</svg>
EOF
if command -v gtk-update-icon-cache >/dev/null 2>&1; then
    gtk-update-icon-cache -f -t /usr/share/icons/hicolor >/dev/null 2>&1 || true
fi

cat > /usr/share/applications/teos-store.desktop <<'EOF'
[Desktop Entry]
Name=TeOS Store
Comment=Магазин приложений TeOS (Flathub + FlatPark + APT)
Exec=/usr/local/bin/teos-store
Icon=teos-store
Terminal=false
Type=Application
Categories=System;PackageManager;
Keywords=store;apps;flatpak;flathub;flatpark;apt;магазин;
EOF

echo "=== 4. Configuring Flatpak --user remotes (Flathub + FlatPark) for $TARGET_USER ==="
sudo -u "$TARGET_USER" flatpak --user remote-add --if-not-exists flathub https://dl.flathub.org/repo/flathub.flatpakrepo || true
sudo -u "$TARGET_USER" flatpak --user remote-add --if-not-exists flatpark https://dl.flatpark.org/flatpark.flatpakrepo || true

echo "DONE! Launch 'TeOS Store' from the GNOME app grid or run: teos-store"
