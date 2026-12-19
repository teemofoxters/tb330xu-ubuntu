#!/usr/bin/env python3
"""
Read-only Android LP (super) parser + safe overlayfs mounter for TB330XU LTE modem.
Mounts system_a & vendor_a read-only, symlinks /system and /vendor,
and mounts nvdata/protect1/protect2/nvcfg with read-only lower + tmpfs upper
so eMMC NVRAM/calibration partitions are NEVER written to.
"""
import os, struct, subprocess, sys

SUPER = "/dev/block/by-name/super"
LP_GEOMETRY_OFFSET = 4096
LP_GEOMETRY_MAGIC = 0x616c4467
LP_METADATA_HEADER_MAGIC = 0x414C5030

def run(cmd, check=True):
    print("+", " ".join(cmd))
    return subprocess.run(cmd, check=check)

def parse_super(path):
    with open(path, "rb") as f:
        f.seek(LP_GEOMETRY_OFFSET)
        geom = f.read(52)
        magic, struct_size = struct.unpack_from("<II", geom, 0)
        assert magic == LP_GEOMETRY_MAGIC, f"bad geometry magic {hex(magic)}"
        metadata_max_size, metadata_slot_count, logical_block_size = struct.unpack_from("<III", geom, 40)
        # Primary metadata starts at 4096 + 4096*2 = 12288 (0x3000)
        f.seek(12288)
        hdr = f.read(256)
        h_magic, maj, min_, h_size = struct.unpack_from("<IHHI", hdr, 0)
        assert h_magic == LP_METADATA_HEADER_MAGIC, f"bad hdr magic {hex(h_magic)}"
        # Table descriptors start at offset 80 in LpMetadataHeader
        # Each descriptor: offset (u32), num_entries (u32), entry_size (u32)
        part_off, part_num, part_esize = struct.unpack_from("<III", hdr, 80)
        ext_off, ext_num, ext_esize = struct.unpack_from("<III", hdr, 92)
        base = 12288 + h_size
        f.seek(base + ext_off)
        extents = []
        for _ in range(ext_num):
            e = f.read(ext_esize)
            num_sectors, target_type, target_data, target_source = struct.unpack_from("<QIQI", e, 0)
            extents.append((num_sectors, target_type, target_data, target_source))
        f.seek(base + part_off)
        parts = {}
        for _ in range(part_num):
            p = f.read(part_esize)
            name = p[:36].split(b"\x00", 1)[0].decode()
            attrs, first_ext, num_ext = struct.unpack_from("<III", p, 36)
            parts[name] = extents[first_ext:first_ext + num_ext]
        return parts

parts = parse_super(SUPER)
print("Found logical partitions:", sorted(parts.keys()))

for name in ("system_a", "vendor_a"):
    assert name in parts, f"{name} not found in super"
    exts = parts[name]
    print(f"  {name}: {len(exts)} extent(s): {exts}")
    mnt = f"/mnt/android/{name}"
    os.makedirs(mnt, exist_ok=True)
    if os.path.ismount(mnt):
        continue
    if len(exts) == 1 and exts[0][1] == 0:
        num_sec, _, start_sec, _ = exts[0]
        off = start_sec * 512
        sz = num_sec * 512
        # Try ext4 then erofs
        r = run(["mount", "-o", f"ro,loop,offset={off},sizelimit={sz}", SUPER, mnt], check=False)
        if r.returncode != 0:
            run(["mount", "-t", "erofs", "-o", f"ro,loop,offset={off},sizelimit={sz}", SUPER, mnt])
    else:
        # Build dmsetup linear table
        lines = []
        cur = 0
        for num_sec, ttype, tdata, _ in exts:
            if ttype == 0:
                lines.append(f"{cur} {num_sec} linear {SUPER} {tdata}")
            else:
                lines.append(f"{cur} {num_sec} zero")
            cur += num_sec
        dm = f"and_{name}"
        subprocess.run(["dmsetup", "remove", dm], stderr=subprocess.DEVNULL)
        p = subprocess.Popen(["dmsetup", "create", "--readonly", "--noudevsync", dm], stdin=subprocess.PIPE, text=True)
        p.communicate("\n".join(lines) + "\n")
        assert p.returncode == 0, f"dmsetup create {dm} failed"
        dev = None
        for entry in sorted(os.listdir("/sys/block")):
            if entry.startswith("dm-"):
                try:
                    if open(f"/sys/block/{entry}/dm/name").read().strip() == dm:
                        dev = f"/dev/{entry}"
                        break
                except OSError:
                    pass
        assert dev, f"dm device for {dm} not found"
        r = run(["mount", "-o", "ro", dev, mnt], check=False)
        if r.returncode != 0:
            run(["mount", "-t", "erofs", "-o", "ro", dev, mnt])

# Symlink /system and /vendor (Ubuntu does not use these paths)
sys_root = "/mnt/android/system_a/system" if os.path.isdir("/mnt/android/system_a/system") else "/mnt/android/system_a"
for link, target in [("/system", sys_root), ("/vendor", "/mnt/android/vendor_a")]:
    if os.path.islink(link):
        os.unlink(link)
    if not os.path.exists(link):
        os.symlink(target, link)

# Safe read-only + tmpfs overlay for nvdata, protect1, protect2, nvcfg
nv_map = [
    ("nvdata", "nvdata"),
    ("protect1", "protect_f"),
    ("protect2", "protect_s"),
    ("nvcfg", "nvcfg"),
]
for part, mname in nv_map:
    ro_dir = f"/mnt/vendor_ro/{mname}"
    up_dir = f"/run/modem_ovl/{mname}/upper"
    wk_dir = f"/run/modem_ovl/{mname}/work"
    dst_dir = f"/mnt/vendor/{mname}"
    for d in (ro_dir, up_dir, wk_dir, dst_dir):
        os.makedirs(d, exist_ok=True)
    if not os.path.ismount(ro_dir):
        run(["mount", "-o", "ro,noload", f"/dev/block/by-name/{part}", ro_dir])
    if not os.path.ismount(dst_dir):
        run(["mount", "-t", "overlay", "overlay",
             "-o", f"lowerdir={ro_dir},upperdir={up_dir},workdir={wk_dir}", dst_dir])

for d in ("/mnt/vendor/nvdata/md", "/mnt/vendor/nvdata/md_cmn", "/data/vendor/mdlpm", "/data/vendor_de/md", "/dev/radio"):
    os.makedirs(d, exist_ok=True)

print("ALL_READY!")
print("linker64:", os.path.exists("/system/bin/linker64"))
print("ccci_mdinit:", os.path.exists("/vendor/bin/ccci_mdinit"))
print("ccci_rpcd:", os.path.exists("/vendor/bin/ccci_rpcd"))
