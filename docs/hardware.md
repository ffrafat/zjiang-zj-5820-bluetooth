# Zjiang ZJ-5820: hardware facts

What we know about the printer: the maker's official specifications, and what we measured on a real unit. Anything marked *unknown* is an open question: if you can answer it, please [open a printer report](../CONTRIBUTING.md#report-your-printer).

## Is this your printer?

The ZJ-5820 is made by **Shenzhen Zijiang Electronics Co., Ltd.** (brand **Zjiang**) and is resold under many other brand names, often without "Zjiang" anywhere on the box. Official product page: **[zjiang.com: ZJ-5820 Portable Bluetooth Thermal Label Printer](http://www.zjiang.com/en/init.php/product/index?id=81)** (photos there).

<p align="center">
  <img src="images/zj-5820.jpg" width="300" alt="Zjiang ZJ-5820 thermal label printer, angled view">
  <img src="images/zj-5820-top.jpg" width="300" alt="Zjiang ZJ-5820 from the top, lid open">
  <br><sub>Photos: <a href="http://www.zjiang.com/en/init.php/product/index?id=81">Zjiang official product page</a></sub>
</p>

It is probably the same printer if:

- It's a small, dark grey box with a black lid, the paper slot and tear bar across the middle, and **two round buttons** next to it: paper feed and power, with two small indicator lights.
- It has a **USB-C** port on the side.
- It takes 58 mm (2 in) labels or receipt rolls, up to 50 mm roll diameter, and charges over USB (5 V).
- It shows up in Bluetooth as **`BlueTooth Printer`**.
- The seller calls it a "58 mm Bluetooth thermal label printer", "2 inch label printer" or "dual mode receipt and label printer", with model number **ZJ-5820** or **5820** in the listing or on the label underneath.

Sold under another name? Please [report it](../CONTRIBUTING.md#report-your-printer) so people searching for that name find this page.

## Official specifications

From the [official product page](http://www.zjiang.com/en/init.php/product/index?id=81), as published on 8 December 2026:

| | |
|---|---|
| Interfaces | USB + Bluetooth |
| Print method | Direct line thermal |
| Print commands | TSPL / ESC/POS ("dual mode") |
| Print speed | 50 mm/s |
| Resolution | 203 dpi |
| Print head life | 50 km |
| Black mark detection | Yes |
| Label (gap) detection | Yes |
| Alarms | Paper out, low battery |
| Paper | Continuous paper, label paper |
| Paper width | 20–50 mm (as listed; the printer is sold as 2 in / 58 mm) |
| Roll diameter | 50 mm |
| Charging | Adapter AC 100–240 V, 50/60 Hz, 0.4 A; DC 5 V / 2 A |
| Battery | 1500 mAh rechargeable Li-ion |

Where our tests differ from this:

| Official | What we saw on our unit |
|---|---|
| ESC/POS supported | ESC/POS print commands are ignored (the printer beeps). Our unit is probably in **label mode**; how to switch modes is *unknown* (a button combination in the manual?) |
| Paper-out alarm | The printer may beep or blink, but the `DLE EOT 1` status byte didn't change in our tests (only `0x16` seen so far) |
| Paper width 20–50 mm | Labels up to 50.8 mm wide print fine; 58 mm continuous roll is *untested* |

## Measured on a real unit

| | |
|---|---|
| Maker | Shenzhen Zijiang Electronics Co., Ltd. (brand Zjiang) |
| Model | ZJ-5820 |
| Type | Direct thermal, 58 mm paper (labels or continuous roll) |
| Resolution | 203 dpi (8 dots per mm) |
| Print head | 384 dots = 48 mm wide |
| Connections | USB-C, Bluetooth Classic (serial port profile) |
| Bluetooth name | `BlueTooth Printer` (exact spelling, capital T) |
| Bluetooth class | Major class Imaging, minor class Printer |
| Command language | TSPL. ESC/POS is ignored in the mode our unit is in. See [protocol.md](protocol.md) |
| Status query | Answers ESC/POS `DLE EOT 1` with one byte (`0x16` when idle) |
| Status over Bluetooth | No paper-out or low-battery code found yet, though the printer has both alarms |
| Bluetooth LE | *unknown*. The phone apps and this project use Bluetooth Classic only |
| Pairing PIN | macOS paired without asking for one. *Unknown* whether other systems ask (try `0000` or `1234`) |
| Firmware versions | *unknown*. No command to read it has been found yet |

### Print head and paper path

The 48 mm print head is centred in the printer, but the paper guides are not: the middle of the paper runs under head dot **209.5**, not dot 192 (the head's middle). That is **17.5 dots, about 2.2 mm**, to one side.

Consequences:

- An image sent as "centre it on the head" prints off-centre on the label. Drivers must centre on dot 209.5.
- On a 2 in (50.8 mm) label only about **43 mm is printable**: the head ends before the label does on one side.
- Units probably differ slightly. The Mac driver has an alignment page with 0.25 mm steps.

### Orientation

With `DIRECTION 1`, the first row of the bitmap prints first and comes out of the printer first, so a label is **upside down** as you read it coming out. The Mac driver rotates every label 180° so it comes out upright. See [protocol.md](protocol.md#orientation).

### Paper

| Paper | Works | TSPL |
|---|---|---|
| Labels with gaps (die-cut stickers) | Yes, tested with 50 × 25 mm (2 × 1 in) | `GAP 2 mm,0 mm` |
| Labels with black marks | Should work, not tested | `BLINE 2 mm,0 mm` |
| 58 mm continuous roll (receipt paper) | Should work, not tested on real paper | `GAP 0 mm,0 mm` |

After changing the roll, labels can print across the gap on every print, not just the first (seen after swapping to a different roll and back). Sending the TSPL command `HOME` (from the vendor programmer manual) feeds to the start of the next label and fixed it. ZJLabel has a **Find Label Start** button on its Printer page that sends `SIZE`, `GAP` and `HOME`. Why the printer stays out of register until then is unconfirmed.

### Only one connection at a time

The printer accepts one Bluetooth connection. If a phone app is connected, a computer can't connect until the phone lets go (close the app or turn off the phone's Bluetooth).
