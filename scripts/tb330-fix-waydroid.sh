#!/usr/bin/env bash
# Waydroid compatibility patch for Android GKI 6.6 kernels WITHOUT CONFIG_PID_NS / CONFIG_USER_NS.
# Verified live on Lenovo Tab M11 (TB330XU / TB330FU) with Panfrost Mali-G52 GPU acceleration.
#
# What it fixes:
#   1. waydroid-net.sh: ignores unsupported iptables CHECKSUM target on GKI 6.6
#   2. LXC config: adds `lxc.namespace.keep = pid ipc user` and `cgroup:rw:force sys:mixed proc`
#   3. Overlay patch on system/lib64/libprocessgroup_setup.so: NOPs `getpid() != 1` in CgroupSetup()
#      so /dev/cgroup_info/cgroup.rc is initialized cleanly without PID namespace
#   4. Overlay patch on system/bin/vold: stubs RestoreconRecursive() to return 0 so vold never
#      deadlocks on SELinux restorecon in Ubuntu (which previously triggered Watchdog killing system_server)
#   5. waydroid-post-stop.sh: cleans up lingering Android processes on stop (never touches ccci modem)
#
# Original system.img is NEVER modified — all binary patches live in /var/lib/waydroid/overlay/.
#
# Usage (after `sudo waydroid init`):
#   curl -fsSL https://raw.githubusercontent.com/teemofoxters/tb330xu-ubuntu/main/scripts/tb330-fix-waydroid.sh | sudo bash
set -euo pipefail

[ "$(id -u)" -eq 0 ] || { echo "Run as root (use sudo)"; exit 1; }

SYSTEM_IMG="/var/lib/waydroid/images/system.img"
LXC_CFG="/var/lib/waydroid/lxc/waydroid/config"
NET_SH="/usr/lib/waydroid/data/scripts/waydroid-net.sh"
POST_STOP_SH="/usr/lib/waydroid/data/scripts/waydroid-post-stop.sh"
OVERLAY="/var/lib/waydroid/overlay"

if [ ! -f "$SYSTEM_IMG" ] || [ ! -f "$LXC_CFG" ]; then
    echo "ERROR: Waydroid is not initialized yet ($SYSTEM_IMG or $LXC_CFG missing)."
    echo "Run 'sudo waydroid init' first, then re-run this script."
    exit 1
fi

echo "=== 1. Patching waydroid-net.sh (ignore missing xt_CHECKSUM on GKI) ==="
if [ -f "$NET_SH" ] && ! grep -q -- '--checksum-fill || true' "$NET_SH"; then
    sed -i 's/--checksum-fill/--checksum-fill || true/g' "$NET_SH"
fi

echo "=== 2. Patching LXC config (shared PID/IPC/User namespaces + rw cgroup2) ==="
if ! grep -q '^lxc\.namespace\.keep' "$LXC_CFG"; then
    printf '\nlxc.namespace.keep = pid ipc user\n' >> "$LXC_CFG"
fi
if grep -q '^lxc\.mount\.auto =' "$LXC_CFG"; then
    sed -i 's/^lxc\.mount\.auto = .*/lxc.mount.auto = cgroup:rw:force sys:mixed proc/' "$LXC_CFG"
else
    printf 'lxc.mount.auto = cgroup:rw:force sys:mixed proc\n' >> "$LXC_CFG"
fi

echo "=== 3. Creating read-only overlay patches for libprocessgroup_setup.so and vold ==="
MNT=$(mktemp -d)
cleanup() {
    umount "$MNT" 2>/dev/null || true
    rmdir "$MNT" 2>/dev/null || true
}
trap cleanup EXIT

mount -o ro "$SYSTEM_IMG" "$MNT"

python3 - "$MNT" "$OVERLAY" <<'PY'
import os
import re
import shutil
import subprocess
import sys

mnt, overlay = sys.argv[1], sys.argv[2]

# Patch 1: CgroupSetup() in libprocessgroup_setup.so — bypass `cmp w0, #1; b.ne ...`
cg_sig = bytes.fromhex("360b00941f040071210e0054")
cg_rep = bytes.fromhex("360b00941f0400711f2003d5")
nop_bytes = bytes.fromhex("1f2003d5")

patched_cg = False
for sub in ("system/lib64/libprocessgroup_setup.so", "system/lib64/bootstrap/libprocessgroup_setup.so"):
    src = os.path.join(mnt, sub)
    if not os.path.exists(src):
        continue
    data = bytearray(open(src, "rb").read())
    dst = os.path.join(overlay, sub)
    os.makedirs(os.path.dirname(dst), exist_ok=True)

    if data.count(cg_rep) == 1:
        print(f"  [already patched] {dst}")
        shutil.copy2(src, dst) if not os.path.exists(dst) else None
        patched_cg = True
        continue

    if data.count(cg_sig) == 1:
        idx = data.index(cg_sig)
        data[idx : idx + len(cg_sig)] = cg_rep
        open(dst, "wb").write(data)
        os.chmod(dst, 0o644)
        print(f"  [patched exact sig] {dst} @ {hex(idx)}")
        patched_cg = True
        continue

    # Fallback: locate `bl <getpid@plt>; cmp w0, #0x1; b.ne` inside CgroupSetup using objdump
    if shutil.which("objdump"):
        out = subprocess.check_output(["objdump", "-d", src], text=True, errors="ignore")
        in_fn = False
        saw_getpid = False
        saw_cmp = False
        patch_off = None
        for line in out.splitlines():
            if re.search(r"<.*CgroupSetup.*>:", line):
                in_fn = True
                continue
            if not in_fn:
                continue
            if re.match(r"^[0-9a-f]+ <", line):
                break
            if "getpid@plt" in line:
                saw_getpid = True
                continue
            if saw_getpid and re.search(r"\bcmp\s+w0,\s*#0x1\b", line):
                saw_cmp = True
                continue
            if saw_cmp and re.search(r"\bb\.ne\b", line):
                m = re.match(r"\s*([0-9a-f]+):", line)
                if m:
                    patch_off = int(m.group(1), 16)
                break
        if patch_off is not None and patch_off + 4 <= len(data):
            # Verify instruction is a b.ne (cond=0x1, top bits 0x54)
            insn = int.from_bytes(data[patch_off : patch_off + 4], "little")
            if (insn & 0xFF00001F) == 0x54000001:
                data[patch_off : patch_off + 4] = nop_bytes
                open(dst, "wb").write(data)
                os.chmod(dst, 0o644)
                print(f"  [patched via objdump] {dst} @ {hex(patch_off)}")
                patched_cg = True
                continue

    raise SystemExit(f"ERROR: Could not locate getpid() != 1 check in {src}")

if not patched_cg:
    raise SystemExit("ERROR: libprocessgroup_setup.so not found in system.img")

# Patch 2: RestoreconRecursive() in system/bin/vold — `mov w0, #0; ret`
vold_sub = "system/bin/vold"
vold_src = os.path.join(mnt, vold_sub)
vold_dst = os.path.join(overlay, vold_sub)
vold_sig = bytes.fromhex("ff8302d1fd7b07a9fdc30191f65708a9")
vold_rep = bytes.fromhex("e0031f2ac0035fd6fdc30191f65708a9")

if os.path.exists(vold_src):
    vdata = open(vold_src, "rb").read()
    os.makedirs(os.path.dirname(vold_dst), exist_ok=True)
    if vdata.count(vold_sig) == 1:
        open(vold_dst, "wb").write(vdata.replace(vold_sig, vold_rep, 1))
        os.chmod(vold_dst, 0o755)
        print(f"  [patched RestoreconRecursive] {vold_dst}")
    elif os.path.exists(vold_dst) and open(vold_dst, "rb").read().count(vold_rep) == 1:
        print(f"  [already patched] {vold_dst}")
    else:
        print(f"  [warning] RestoreconRecursive signature count={vdata.count(vold_sig)} in {vold_src} — skipped")
else:
    print(f"  [warning] {vold_src} not found — skipped")
PY

echo "=== 4. Adding shared-PID cleanup hook to waydroid-post-stop.sh ==="
if [ -f "$POST_STOP_SH" ] && ! grep -q '# tb330-shared-pid-cleanup' "$POST_STOP_SH"; then
    cat >> "$POST_STOP_SH" <<'EOF'

# tb330-shared-pid-cleanup
pkill -9 -f 'surfaceflinger|servicemanager|hwservicemanager|vndservicemanager|keystore2|keymaster|tombstoned|statsd|android\.|vendor\.waydroid|^zygote|^/system/bin/vold' 2>/dev/null || true
EOF
    chmod 755 "$POST_STOP_SH"
fi

echo ""
echo "DONE! Waydroid patches applied safely to $OVERLAY."
echo "Start Waydroid as your regular user:"
echo "  WAYLAND_DISPLAY=wayland-0 XDG_RUNTIME_DIR=/run/user/1000 waydroid session start &"
echo "  WAYLAND_DISPLAY=wayland-0 XDG_RUNTIME_DIR=/run/user/1000 waydroid show-full-ui"
echo "Install any APK with:"
echo "  waydroid app install /path/to/app.apk"
