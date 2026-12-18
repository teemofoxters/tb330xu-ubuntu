#!/usr/bin/env python3
"""Extract only the required TB330XU ZUI 17.0.102 (Android 15) images from the
official Lenovo firmware ZIP on mirrors.lolinet.com using HTTP Range requests
(downloads ~300 MiB instead of the full 6 GiB archive).

Usage:
    python3 scripts/fetch-stock-xu.py [output_dir]
"""
import io
import os
import subprocess
import sys
import zipfile

URL = (
    "https://mirrors.lolinet.com/firmware/lenowow/2023/Tab_M11_2024/TB330XU/"
    "TB330XU_ROW_OPEN_USER_V5_V_ZUI_17.0.102_ST_250416.zip"
)

WANT = {
    "boot.img",
    "boot-debug.img",
    "vendor_boot.img",
    "vendor_boot-debug.img",
    "dtbo.img",
    "vbmeta.img",
    "vendor.img",
    "vendor_dlkm.img",
    "system_dlkm.img",
}


class CurlRemoteFile(io.RawIOBase):
    def __init__(self, url: str):
        self.url = url
        out = subprocess.check_output(
            ["curl", "-sIL", "--retry", "5", "--retry-all-errors", "--max-time", "20", url],
            text=True,
        )
        self.size = 0
        for line in out.splitlines():
            if line.lower().startswith("content-length:"):
                self.size = int(line.split(":", 1)[1].strip())
        self.pos = 0

    def readable(self):
        return True

    def seekable(self):
        return True

    def seek(self, offset, whence=io.SEEK_SET):
        if whence == io.SEEK_SET:
            self.pos = offset
        elif whence == io.SEEK_CUR:
            self.pos += offset
        elif whence == io.SEEK_END:
            self.pos = self.size + offset
        return self.pos

    def tell(self):
        return self.pos

    def readinto(self, b):
        if self.pos >= self.size:
            return 0
        end = min(self.pos + len(b) - 1, self.size - 1)
        data = subprocess.check_output(
            [
                "curl", "-sL", "--retry", "5", "--retry-all-errors", "--retry-delay", "2",
                "--max-time", "300", "-r", f"{self.pos}-{end}", self.url,
            ]
        )
        n = len(data)
        b[:n] = data
        self.pos += n
        return n


def main():
    outdir = sys.argv[1] if len(sys.argv) > 1 else "stock_xu"
    os.makedirs(outdir, exist_ok=True)
    rf = CurlRemoteFile(URL)
    with zipfile.ZipFile(io.BufferedReader(rf, buffer_size=16 * 1024 * 1024)) as zf:
        for info in zf.infolist():
            bn = os.path.basename(info.filename)
            if bn in WANT and "/image/" in info.filename and "mtk_unsigned_images" not in info.filename:
                dst = os.path.join(outdir, bn)
                if os.path.exists(dst) and os.path.getsize(dst) == info.file_size:
                    print(f"SKIP (exists): {dst}")
                    continue
                print(f"Extracting {bn} ({info.compress_size / (1024 * 1024):.2f} MiB compressed)...", flush=True)
                with zf.open(info) as src, open(dst, "wb") as f:
                    while True:
                        chunk = src.read(4 * 1024 * 1024)
                        if not chunk:
                            break
                        f.write(chunk)
                print(f"  OK: {dst} ({os.path.getsize(dst) / (1024 * 1024):.2f} MiB)", flush=True)


if __name__ == "__main__":
    main()
