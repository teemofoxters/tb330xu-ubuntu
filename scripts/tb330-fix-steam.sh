#!/usr/bin/env bash
# Native 64-bit Steam (steamrt64) fix for FEX-Emu on Android GKI 6.6 (no SYSVIPC / USER_NS).
# Verified live on Lenovo Tab M11 (TB330XU / TB330FU).
#
# What it fixes:
#   1. Copies compatible x86_64 libraries from steam-runtime-steamrt into ~/steam-libs/64/
#      while excluding glibc, NSS/NSPR (fixes NSSUTIL_3.94 crash in steamwebhelper), and GPU drivers
#   2. Replaces steamrt `_v2-entry-point` and `run` (pressure-vessel fails without USER_NS / under FEX)
#      with clean direct-exec passthrough wrappers (originals backed up as *.orig)
#   3. Installs /usr/local/bin/steam-fex (with LIBGL_ALWAYS_SOFTWARE=1, LIBGL_DRI3_DISABLE=1,
#      MESA_LOADER_DRIVER_OVERRIDE=llvmpipe, and x86_64 libsysvipc_shim.so preload)
#   4. Adds a GNOME application menu launcher (~/.local/share/applications/steam-fex.desktop)
#
# Run as your regular user (e.g. ubuntu), NOT as root:
#   curl -fsSL https://raw.githubusercontent.com/teemofoxters/tb330xu-ubuntu/main/scripts/tb330-fix-steam.sh | bash
set -euo pipefail

[ "$(id -u)" -ne 0 ] || { echo "Run as your regular user (not root). The script uses sudo only for /usr/local/bin/steam-fex."; exit 1; }

STEAM_DIR="$HOME/.local/share/Steam"
STEAMRT_DIR="$STEAM_DIR/steamrt64/pv-runtime/steam-runtime-steamrt"
STEAM_BIN="$STEAM_DIR/steamrt64/steam"

if [ ! -f "$STEAM_BIN" ]; then
    echo "ERROR: $STEAM_BIN not found."
    echo "Install Steam and let it complete its initial update under FEX-Emu first."
    exit 1
fi

echo "=== 1. Populating ~/steam-libs/64/ (excluding glibc, NSS/NSPR, GPU libs) ==="
RT_LIB=""
for cand in "$STEAMRT_DIR"/var/tmp-*/usr/lib/x86_64-linux-gnu "$STEAMRT_DIR"/steamrt3c_platform_*/files/lib/x86_64-linux-gnu; do
    if [ -d "$cand" ] && [ -e "$cand/libXtst.so.6" ]; then
        RT_LIB="$cand"
        break
    fi
done

mkdir -p "$HOME/steam-libs/64"
if [ -n "$RT_LIB" ]; then
    echo "  source: $RT_LIB"
    rm -f "$HOME/steam-libs/64/"*
    for f in "$RT_LIB"/*.so*; do
        [ -e "$f" ] || continue
        n=$(basename "$f")
        case "$n" in
            libc.so*|ld-linux*|libm.so*|libdl.so*|librt.so*|libpthread.so*|libresolv.so*|\
            libnss*|libnspr*|libsmime*|libssl3*|libplc4*|libplds4*|libsoftokn*|libfreebl*|\
            libGL*|libEGL*|libvulkan*|libdrm*|libgbm*)
                continue
                ;;
        esac
        cp -a "$f" "$HOME/steam-libs/64/"
    done
    echo "  copied $(ls -1 "$HOME/steam-libs/64/" | wc -l) libraries"
else
    echo "  [warning] steamrt var/tmp-*/usr/lib/x86_64-linux-gnu not found; removing conflicting NSS/NSPR libs only"
    rm -f "$HOME/steam-libs/64/"libnss* "$HOME/steam-libs/64/"libnspr* "$HOME/steam-libs/64/"libsmime* \
          "$HOME/steam-libs/64/"libssl3* "$HOME/steam-libs/64/"libplc4* "$HOME/steam-libs/64/"libplds4* \
          "$HOME/steam-libs/64/"libsoftokn* "$HOME/steam-libs/64/"libfreebl*
fi

echo "=== 2. Patching steamrt _v2-entry-point and run (bypass pressure-vessel) ==="
if [ -d "$STEAMRT_DIR" ]; then
    for target in "$STEAMRT_DIR/_v2-entry-point" "$STEAMRT_DIR/run"; do
        [ -e "$target" ] || continue
        [ -f "${target}.orig" ] || cp -a "$target" "${target}.orig"
        cat > "$target" <<'EOF'
#!/bin/sh
while [ $# -gt 0 ]; do
    if [ "$1" = "--" ]; then shift; break; fi
    shift
done
export PRESSURE_VESSEL_RUNTIME=1
export LD_LIBRARY_PATH="$HOME/.local/share/Steam/steamrt64:$HOME/steam-libs/64:$LD_LIBRARY_PATH"
exec "$@"
EOF
        chmod +x "$target"
        echo "  patched $target"
    done
else
    echo "  [warning] $STEAMRT_DIR not found — skipping entry-point patch"
fi

echo "=== 3. Installing /usr/local/bin/steam-fex ==="
sudo tee /usr/local/bin/steam-fex >/dev/null <<'EOF'
#!/bin/sh
D="${DISPLAY:-$(ls /tmp/.X11-unix/ 2>/dev/null | head -1 | sed 's/^X/:/')}"
XA="${XAUTHORITY:-$(ls /run/user/$(id -u)/.mutter-Xwaylandauth.* 2>/dev/null | head -1)}"
export DISPLAY="${D:-:0}"
[ -n "$XA" ] && export XAUTHORITY="$XA"
export WAYLAND_DISPLAY="${WAYLAND_DISPLAY:-wayland-0}"
export XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"
export LIBGL_ALWAYS_SOFTWARE=1
export LIBGL_DRI3_DISABLE=1
export MESA_LOADER_DRIVER_OVERRIDE=llvmpipe
export PRESSURE_VESSEL_RUNTIME=1
exec FEXBash -c 'LD_LIBRARY_PATH="$HOME/.local/share/Steam/steamrt64:$HOME/steam-libs/64" LD_PRELOAD="$HOME/sysvipc-shim/lib/x86_64-linux-gnu/libsysvipc_shim.so" "$HOME/.local/share/Steam/steamrt64/steam" -no-cef-sandbox -noverifyfiles -cef-disable-gpu "$@"' -- "$@"
EOF
sudo chmod +x /usr/local/bin/steam-fex

echo "=== 4. Creating GNOME desktop entry ==="
mkdir -p "$HOME/.local/share/applications"
cat > "$HOME/.local/share/applications/steam-fex.desktop" <<'EOF'
[Desktop Entry]
Name=Steam
Comment=Steam Client (64-bit via FEX-Emu)
Exec=/usr/local/bin/steam-fex %U
Icon=steam
Terminal=false
Type=Application
Categories=Game;Network;
EOF

echo ""
echo "DONE! Launch Steam from the GNOME app grid or run: steam-fex"
