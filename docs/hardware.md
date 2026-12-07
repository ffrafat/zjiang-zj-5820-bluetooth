# Zjiang ZJ-5820: hardware facts

What we know about the printer, measured on a real unit. Anything marked *unknown* is an open question: if you can answer it, please [open a printer report](../CONTRIBUTING.md#report-your-printer).

| | |
|---|---|
| Maker | Zjiang (as printed on the case; see below) |
| Model | ZJ-5820 |
| Type | Direct thermal, 58 mm paper (labels or continuous roll) |
| Resolution | 203 dpi (8 dots per mm) |
| Print head | 384 dots = 48 mm wide |
| Connections | USB, Bluetooth Classic (serial port profile) |
| Bluetooth name | `BlueTooth Printer` (exact spelling, capital T) |
| Bluetooth class | Major class Imaging, minor class Printer |
| Command language | TSPL (label mode). See [protocol.md](protocol.md) |
| Status query | Answers ESC/POS `DLE EOT 1` with one byte (`0x16` when idle) |
| Sensors it can report | None found: no paper-out or cover-open status over Bluetooth |
| Bluetooth LE | *unknown*. The phone apps and this project use Bluetooth Classic only |
| Pairing PIN | macOS paired without asking for one. *Unknown* whether other systems ask (try `0000` or `1234`) |
| Firmware versions | *unknown*. No command to read it has been found yet |

The maker's name: the case says Zjiang. Who actually makes the board, and which other brands sell the same printer, is not known yet. If yours looks identical but carries another name, please report it so people searching for that name can find this.

## Print head and paper path

The 48 mm print head is centred in the printer, but the paper guides are not: the middle of the paper runs under head dot **209.5**, not dot 192 (the head's middle). That is **17.5 dots, about 2.2 mm**, to one side.

Consequences:

- An image sent as "centre it on the head" prints off-centre on the label. Drivers must centre on dot 209.5.
- On a 2 in (50.8 mm) label only about **43 mm is printable**: the head ends before the label does on one side.
- Units probably differ slightly. The Mac driver has an alignment page with 0.25 mm steps.

## Orientation

With `DIRECTION 1`, the first row of the bitmap prints first and comes out of the printer first, so a label is **upside down** as you read it coming out. The Mac driver rotates every label 180° so it comes out upright. See [protocol.md](protocol.md#orientation).

## Paper

| Paper | Works | TSPL |
|---|---|---|
| Labels with gaps (die-cut stickers) | Yes, tested with 50 × 25 mm (2 × 1 in) | `GAP 2 mm,0 mm` |
| Labels with black marks | Should work, not tested | `BLINE 2 mm,0 mm` |
| 58 mm continuous roll (receipt paper) | Should work, not tested on real paper | `GAP 0 mm,0 mm` |

The gap sensor finds the gap between labels by itself after a few labels. If the first label after loading paper prints across a gap, print one more.

## Only one connection at a time

The printer accepts one Bluetooth connection. If a phone app is connected, a computer can't connect until the phone lets go (close the app or turn off the phone's Bluetooth).
