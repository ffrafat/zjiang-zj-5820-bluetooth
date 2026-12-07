#!/usr/bin/env python3
"""Print to a Zjiang ZJ-5820 over its Bluetooth serial port (macOS, Linux, Windows).

    python3 zj5820.py --port /dev/cu.BlueToothPrinter --test          # macOS
    python3 zj5820.py --port /dev/rfcomm0 label.png                    # Linux (needs Pillow for PNG)
    python3 zj5820.py --port COM5 --size 40x30 label.pbm               # Windows
    python3 zj5820.py --out job.tspl --test                            # just write the bytes

Images: PBM (P4) works with no extra packages; PNG/JPG/etc. need Pillow (pip install pillow).
The image is scaled to fit the label, thresholded to black and white, centred on the paper and
rotated 180 degrees so the label comes out upright. With pyserial installed (pip install pyserial)
the script also waits for the printer to confirm it received the label.

See ../../docs/protocol.md for what the bytes mean.
"""
import argparse
import sys
import time

DPI = 203
HEAD_DOTS = 384          # 48 mm print head
PATH_CENTER = 209.5      # head dot under the middle of the paper (the paper path is off-centre)


def dots(mm):
    return int(round(mm * DPI / 25.4))


# ---------------------------------------------------------------- images (lists of rows of 0/1, 1 = black)

def test_image(w, h):
    """A frame 5 mm in from the sides and 3 mm from top and bottom, with a cross and an arrow pointing up."""
    img = [[0] * w for _ in range(h)]
    x0, x1, y0, y1 = dots(5), w - 1 - dots(5), dots(3), h - 1 - dots(3)
    for t in range(3):                                       # 3-dot frame
        for x in range(x0, x1 + 1):
            img[y0 + t][x] = img[y1 - t][x] = 1
        for y in range(y0, y1 + 1):
            img[y][x0 + t] = img[y][x1 - t] = 1
    cx, cy = w // 2, h // 2
    for d in range(-dots(4), dots(4) + 1):                   # centre cross
        for t in (-1, 0, 1):
            img[cy + t][cx + d] = img[cy + d][cx + t] = 1
    for i in range(dots(3)):                                 # arrow head above the cross: "this way up"
        y = y0 + dots(2) + i
        for x in range(cx - i // 2, cx + i // 2 + 1):
            img[y][x] = 1
    return img


def read_pbm(path):
    data = open(path, "rb").read()
    fields, pos = [], 0
    while len(fields) < 3:                                   # magic, width, height (skip comments)
        while data[pos:pos + 1].isspace():
            pos += 1
        if data[pos:pos + 1] == b"#":
            pos = data.index(b"\n", pos)
            continue
        end = pos
        while not data[end:end + 1].isspace():
            end += 1
        fields.append(data[pos:end])
        pos = end
    if fields[0] != b"P4":
        sys.exit("only binary PBM (P4) is supported without Pillow")
    w, h = int(fields[1]), int(fields[2])
    pos += 1
    rb = (w + 7) // 8
    return [[(data[pos + y * rb + x // 8] >> (7 - x % 8)) & 1 for x in range(w)] for y in range(h)]


def read_image(path):
    if path.lower().endswith(".pbm"):
        return read_pbm(path)
    try:
        from PIL import Image
    except ImportError:
        sys.exit("PNG/JPG need Pillow: pip install pillow (or use a .pbm file)")
    im = Image.open(path).convert("L")
    w, h = im.size
    px = im.load()
    return [[1 if px[x, y] < 140 else 0 for x in range(w)] for y in range(h)]


def fit(img, w, h):
    """Scale (nearest neighbour) to fit w x h, keeping the aspect ratio, centred on a white label."""
    ih, iw = len(img), len(img[0])
    s = min(w / iw, h / ih)
    sw, sh = max(1, int(iw * s)), max(1, int(ih * s))
    ox, oy = (w - sw) // 2, (h - sh) // 2
    out = [[0] * w for _ in range(h)]
    for y in range(sh):
        row = img[min(ih - 1, int(y / s))]
        for x in range(sw):
            out[oy + y][ox + x] = row[min(iw - 1, int(x / s))]
    return out


# ---------------------------------------------------------------- TSPL

def tspl(img, wmm, hmm, gap_mm=2, darkness=10, speed=2, copies=1, upright=True):
    h, w = len(img), len(img[0])
    wb = HEAD_DOTS // 8
    gap = "GAP 0 mm,0 mm" if wmm >= 57.5 else f"GAP {gap_mm} mm,0 mm"     # 58 mm wide = continuous roll
    head = (f"SIZE {wmm:.1f} mm,{hmm:.1f} mm\r\n{gap}\r\nDIRECTION 1\r\nREFERENCE 0,0\r\n"
            f"DENSITY {darkness}\r\nSPEED {speed}\r\nCLS\r\nBITMAP 0,0,{wb},{h},0,")
    bits = bytearray(b"\xff" * (wb * h))                     # 1 = white, 0 = black
    half = (w - 1) / 2
    right, left = int(round(PATH_CENTER + half)), int(round(PATH_CENTER - half))
    for hy in range(h):
        sy = h - 1 - hy if upright else hy
        row = img[sy]
        for hx in range(HEAD_DOTS):
            sx = right - hx if upright else hx - left
            if 0 <= sx < w and row[sx]:
                bits[hy * wb + hx // 8] &= ~(0x80 >> (hx % 8)) & 0xFF
    return head.encode() + bytes(bits) + f"\r\nPRINT 1,{copies}\r\n".encode()


# ---------------------------------------------------------------- sending

def send(port, data):
    try:
        import serial                                        # pyserial: also lets us read the reply
    except ImportError:
        serial = None
    if serial is None:
        with open(port, "wb", buffering=0) as f:
            f.write(data)
        print(f"sent {len(data)} bytes (install pyserial to also check the printer got them)")
        return True
    with serial.Serial(port, 115200, timeout=8) as s:        # the baud rate is ignored over Bluetooth
        s.write(data)
        s.write(b"\x10\x04\x01")                             # DLE EOT 1: status query
        s.flush()
        reply = s.read(1)
    if reply:
        print(f"sent {len(data)} bytes; printer confirmed (status 0x{reply[0]:02x})")
        return True
    print(f"sent {len(data)} bytes but the printer did not answer: is it on, awake and not connected to a phone?")
    return False


def main():
    ap = argparse.ArgumentParser(description="Print to a Zjiang ZJ-5820 label printer over Bluetooth.")
    ap.add_argument("image", nargs="?", help="PBM file (or PNG/JPG with Pillow)")
    ap.add_argument("--test", action="store_true", help="print a test label instead of an image")
    ap.add_argument("--size", default="50.8x25.4", help="label size in mm, WxH (default 50.8x25.4 = 2x1 in)")
    ap.add_argument("--gap", type=int, default=2, help="gap between labels in mm (default 2)")
    ap.add_argument("--darkness", type=int, default=10, help="0-15 (default 10)")
    ap.add_argument("--speed", type=int, default=2, help="print speed (default 2)")
    ap.add_argument("--copies", type=int, default=1)
    ap.add_argument("--port", help="serial port: /dev/cu.BlueToothPrinter, /dev/rfcomm0, COM5 ...")
    ap.add_argument("--out", help="write the TSPL bytes to this file instead of printing")
    a = ap.parse_args()
    if not (a.test or a.image) or not (a.port or a.out):
        ap.error("give an image or --test, and --port or --out")

    wmm, hmm = (float(v) for v in a.size.lower().split("x"))
    w, h = dots(wmm), dots(hmm)
    img = test_image(w, h) if a.test else fit(read_image(a.image), w, h)
    data = tspl(img, wmm, hmm, a.gap, a.darkness, a.speed, a.copies)
    if a.out:
        open(a.out, "wb").write(data)
        print(f"wrote {len(data)} bytes to {a.out}")
    if a.port:
        t = time.time()
        ok = send(a.port, data)
        print(f"took {time.time() - t:.1f} s")
        sys.exit(0 if ok else 1)


if __name__ == "__main__":
    main()
