#!/usr/bin/env python3
"""
Replace "Powered by Android" with "Powered by Linux" in a stock MediaTek
Lenovo Tab M11 (TB330XU / TB330FU) logo.bin.

Usage:
    python3 make-logo-linux.py <stock_logo.bin> <out_logo_linux.bin> [--preview preview.png]

Requires: Pillow (pip install pillow)
"""
import argparse
import os
import struct
import zlib
from PIL import Image, ImageDraw, ImageFont

FONT_REGULAR_CANDIDATES = [
    "/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf",
    "/usr/share/fonts/truetype/liberation/LiberationSans-Regular.ttf",
    "/System/Library/Fonts/Supplemental/Arial.ttf",
    "/System/Library/Fonts/SFNS.ttf",
]
FONT_BOLD_CANDIDATES = [
    "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf",
    "/usr/share/fonts/truetype/liberation/LiberationSans-Bold.ttf",
    "/System/Library/Fonts/Supplemental/Arial Bold.ttf",
    "/System/Library/Fonts/SFNS.ttf",
]


def load_font(candidates, size):
    for p in candidates:
        if os.path.exists(p):
            try:
                return ImageFont.truetype(p, size)
            except Exception:
                pass
    return ImageFont.load_default()


def main():
    ap = argparse.ArgumentParser(description="Build Powered by Linux logo.bin for Lenovo Tab M11")
    ap.add_argument("stock_logo", help="Path to stock logo.bin")
    ap.add_argument("out_logo", help="Output path for modified logo.bin")
    ap.add_argument("--preview", help="Optional path to save landscape preview PNG")
    args = ap.parse_args()

    orig_bin = open(args.stock_logo, "rb").read()
    assert orig_bin[:4] == b"\x88\x16\x88\x58", "Not a MediaTek logo.bin (bad magic)"

    hdr512 = bytearray(orig_bin[:512])
    body = orig_bin[512:]
    n, old_total = struct.unpack_from("<II", body, 0)
    offs = list(struct.unpack_from(f"<{n}I", body, 8))

    # Extract index 0 (1200x1920 BGRA)
    st0, en0 = offs[0], offs[1]
    raw0 = zlib.decompress(body[st0:en0])
    assert len(raw0) == 1200 * 1920 * 4, f"Unexpected splash size {len(raw0)}"

    orig = Image.frombuffer("RGBA", (1200, 1920), raw0, "raw", "BGRA", 0, 1).convert("RGB")
    land = orig.rotate(90, expand=True)  # 1920x1200 landscape (camera top)

    draw = ImageDraw.Draw(land)
    draw.rectangle([0, 930, 1920, 1200], fill=(0, 0, 0))

    font_reg = load_font(FONT_REGULAR_CANDIDATES, 32)
    font_bold = load_font(FONT_BOLD_CANDIDATES, 68)

    t1 = "Powered by"
    b1 = draw.textbbox((0, 0), t1, font=font_reg)
    w1 = b1[2] - b1[0]
    draw.text(((1920 - w1) // 2, 985), t1, font=font_reg, fill=(195, 195, 195))

    t2 = "Linux"
    b2 = draw.textbbox((0, 0), t2, font=font_bold)
    w2, h2 = b2[2] - b2[0], b2[3] - b2[1]
    y2 = 1028
    draw.text(((1920 - w2) // 2, y2), t2, font=font_bold, fill=(255, 255, 255))

    line_w = w2 + 24
    draw.rounded_rectangle(
        [(1920 - line_w) // 2, y2 + h2 + 18, (1920 + line_w) // 2, y2 + h2 + 24],
        radius=3,
        fill=(233, 84, 32),
    )

    if args.preview:
        land.save(args.preview)

    final_img = land.rotate(-90, expand=True).convert("RGBA")
    raw_bgra = final_img.tobytes("raw", "BGRA")
    new_z = zlib.compress(raw_bgra, level=9)

    # Replace both index 0 (LK splash) and index 48 (kernel handoff splash)
    chunks = []
    for i in range(n):
        st = offs[i]
        en = offs[i + 1] if i + 1 < n else old_total
        chunks.append(new_z if i in (0, 48) else body[st:en])

    cur = 8 + 4 * n
    new_offs = []
    for c in chunks:
        new_offs.append(cur)
        cur += len(c)
    new_total = cur

    new_body = struct.pack("<II", n, new_total) + struct.pack(f"<{n}I", *new_offs) + b"".join(chunks)
    struct.pack_into("<I", hdr512, 4, len(new_body))
    trailer = orig_bin[512 + old_total:]
    out_bin = bytes(hdr512) + new_body + trailer

    out_dir = os.path.dirname(args.out_logo)
    if out_dir:
        os.makedirs(out_dir, exist_ok=True)
    open(args.out_logo, "wb").write(out_bin)
    print(f"Built {args.out_logo} ({len(out_bin)} bytes, splash={len(new_z)} bytes)")


if __name__ == "__main__":
    main()
