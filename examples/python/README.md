# Print to a ZJ-5820 over Bluetooth with Python

[`zj5820.py`](zj5820.py) prints an image or a test label to a Zjiang ZJ-5820 through its Bluetooth serial port. No driver needed. One file, no required packages, works on macOS, Linux and Windows.

It is also the shortest complete description of how to drive the printer: about 100 lines from image to TSPL bytes. Start here if you're porting to a new platform.

## Use

1. Pair the printer (`BlueTooth Printer`) in your system's Bluetooth settings.
2. Find its serial port:
   - macOS: `/dev/cu.BlueToothPrinter`
   - Linux: `sudo rfcomm bind 0 <printer address> 1`, then `/dev/rfcomm0`
   - Windows: Bluetooth settings → More Bluetooth options → COM Ports, the *Outgoing* port for the printer (e.g. `COM5`)
3. Print a test label:

```bash
python3 zj5820.py --port /dev/cu.BlueToothPrinter --test
```

```bash
python3 zj5820.py --port /dev/rfcomm0 --size 40x30 label.png
```

| Option | |
|---|---|
| `--test` | Print a frame and a centre cross instead of an image (good for checking alignment) |
| `--size WxH` | Label size in mm, default `50.8x25.4` (2 × 1 in). 58 mm wide = continuous roll |
| `--gap`, `--darkness`, `--speed`, `--copies` | See [protocol.md](../../docs/protocol.md) |
| `--out file` | Write the TSPL bytes to a file instead of (or as well as) printing |

Optional packages: `pip install pillow` for PNG/JPG (PBM works without it), `pip install pyserial` to also check that the printer received the label.

## Status

Checked: the bytes it builds decode to the expected image, with the same centring and rotation as the Mac driver. Printing through the serial port on each system: please report your results in an issue, with your OS.

On a Mac, prefer the [Mac driver](../../macos/README.md) for everyday printing: it adds the printer to every print dialog.
