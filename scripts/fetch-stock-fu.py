#!/usr/bin/env python3
"""
Download only the required stock images from the official Lenovo Tab M11 Wi-Fi
(TB330FU) Android 15 (ZUI 17.0.074 ROW) firmware ZIP via HTTP Range requests.

Usage:
    python3 fetch-stock-fu.py <output_dir>
"""
import os, struct, subprocess, sys, zlib

URL = "https://mirrors.lolinet.com/firmware/lenowow/2023/Tab_M11_2024/TB330FU/TB330FU_ROW_OPEN_USER_V5_V_ZUI_17.0.074_ST_250417.zip"
WANT = {
    "boot.img",
    "boot-debug.img",
    "vendor_boot.img",
    "vendor_boot-debug.img",
    "dtbo.img",
    "vbmeta.img",
    "logo.bin",
    "vendor.img",
    "vendor_dlkm.img",
    "system_dlkm.img",
}


def range_get(start, end):
    return subprocess.check_output(["curl", "-fsSL", "-r", f"{start}-{end}", URL])


def main():
    outdir = sys.argv[1] if len(sys.argv) > 1 else "stock_fu"
    os.makedirs(outdir, exist_ok=True)
    hdr = subprocess.check_output(["curl", "-fsSI", URL]).decode("utf-8", "ignore")
    total = int([l.split(":")[1].strip() for l in hdr.splitlines() if l.lower().startswith("content-length:")][0])
    tail = range_get(total - 65536, total - 1)
    eocd = tail.rfind(b"PK\x05\x06")
    cd_size, cd_off = struct.unpack_from("<II", tail, eocd + 12)
    z64loc = tail.rfind(b"PK\x06\x07")
    if z64loc >= 0 and (cd_off == 0xFFFFFFFF or cd_size == 0xFFFFFFFF):
        z64_off = struct.unpack_from("<Q", tail, z64loc + 8)[0]
        z64 = range_get(z64_off, z64_off + 64)
        cd_size, cd_off = struct.unpack_from("<QQ", z64, 40)

    cd = range_get(cd_off, cd_off + cd_size - 1)
    pos = 0
    while pos < len(cd):
        if cd[pos : pos + 4] != b"PK\x01\x02":
            break
        comp_method = struct.unpack_from("<H", cd, pos + 10)[0]
        comp_sz, uncomp_sz = struct.unpack_from("<II", cd, pos + 20)
        nlen, elen, clen = struct.unpack_from("<HHH", cd, pos + 28)
        lh_off = struct.unpack_from("<I", cd, pos + 42)[0]
        name = cd[pos + 46 : pos + 46 + nlen].decode("utf-8", "ignore")
        extra = cd[pos + 46 + nlen : pos + 46 + nlen + elen]
        if lh_off == 0xFFFFFFFF or comp_sz == 0xFFFFFFFF or uncomp_sz == 0xFFFFFFFF:
            ep = 0
            while ep + 4 <= len(extra):
                eid, esz = struct.unpack_from("<HH", extra, ep)
                if eid == 1:
                    vals = list(struct.unpack_from(f"<{esz // 8}Q", extra, ep + 4))
                    vi = 0
                    if uncomp_sz == 0xFFFFFFFF: uncomp_sz = vals[vi]; vi += 1
                    if comp_sz == 0xFFFFFFFF: comp_sz = vals[vi]; vi += 1
                    if lh_off == 0xFFFFFFFF: lh_off = vals[vi]; vi += 1
                ep += 4 + esz
        base = os.path.basename(name)
        if base in WANT:
            dst = os.path.join(outdir, base)
            if os.path.exists(dst) and os.path.getsize(dst) == uncomp_sz:
                print(f"SKIP {base} (already present)")
            else:
                print(f"FETCH {base} ({comp_sz // 1048576} MiB)...")
                lh = range_get(lh_off, lh_off + 256)
                ln, le = struct.unpack_from("<HH", lh, 26)
                data_off = lh_off + 30 + ln + le
                raw = range_get(data_off, data_off + comp_sz - 1)
                if comp_method == 8:
                    raw = zlib.decompress(raw, -15)
                open(dst, "wb").write(raw)
                print(f"  saved {dst} ({len(raw)} bytes)")
        pos += 46 + nlen + elen + clen


if __name__ == "__main__":
    main()
