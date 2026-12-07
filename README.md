<p align="center"><img src="docs/icon.png" width="128" alt="Zjiang ZJ-5820 Bluetooth driver icon"></p>

<h1 align="center">Zjiang ZJ-5820 Bluetooth Driver for Mac<br><sub>and everything known about printing to the ZJ-5820</sub></h1>

<p align="center">
  <a href="macos/README.md"><b>Mac driver</b></a> ·
  <a href="docs/protocol.md">Protocol (TSPL)</a> ·
  <a href="docs/bluetooth.md">Bluetooth</a> ·
  <a href="docs/hardware.md">Hardware</a> ·
  <a href="docs/platforms.md">Linux / Windows / Android</a> ·
  <a href="docs/faq.md">FAQ</a>
</p>

The **Zjiang ZJ-5820** is a cheap 58 mm Bluetooth thermal label printer, sold with a phone app and a USB-only driver, and almost no documentation. Most guides, forum answers and even the official material say you can't print to it over Bluetooth from a Mac or PC.

**You can.** This repository has a working **Bluetooth printer driver for macOS**, and documents everything we learned getting there, so the printer can be supported on every other platform too.

> Independent open-source project. Not affiliated with or endorsed by Zjiang.

### Which printer is this?

<p align="center"><img src="docs/images/zj-5820.jpg" width="320" alt="Zjiang ZJ-5820 58 mm Bluetooth thermal label printer"><br><sub>Zjiang ZJ-5820. Photo: <a href="http://www.zjiang.com/en/init.php/product/index?id=81">Zjiang</a></sub></p>

The **ZJ-5820** by Shenzhen Zijiang Electronics (brand Zjiang): a small dark-grey 58 mm (2 in) Bluetooth + USB thermal printer for labels and receipts, with a feed and a power button on top and a USB-C port on the side, which shows up in Bluetooth as `BlueTooth Printer`. It's resold under many brand names. **[Official product page and photos](http://www.zjiang.com/en/init.php/product/index?id=81)** · [How to tell if yours is one](docs/hardware.md#is-this-your-printer).

## Print from your Mac over Bluetooth

The **[ZJ-5820 Bluetooth Driver for Mac](macos/README.md)** (app name *ZJLabel*) adds the printer to macOS like any other printer:

- Print from **any app with ⌘P**: PDFs, shipping labels, web pages, images.
- Labels come out **upright and centred**, in 18 label sizes, continuous 58 mm roll and custom sizes.
- Darkness, speed, paper type and image mode right in the print dialog.
- Labels wait and print by themselves if the printer is off or asleep, and every label is confirmed by the printer.
- Free, open source, for macOS 13 and later (Apple silicon and Intel).

**[Download and install →](macos/README.md#install)**

## The ZJ-5820 in one table

| | |
|---|---|
| Maker | Shenzhen Zijiang Electronics Co., Ltd. (Zjiang), often rebranded |
| Print head | 203 dpi, 384 dots (48 mm), 50 mm/s, paper up to 58 mm |
| Power | 1500 mAh battery, charges at 5 V / 2 A |
| Bluetooth | Classic, Serial Port Profile (SPP), RFCOMM channel 1, name `BlueTooth Printer` |
| Language | **TSPL** (label printer language). Sold as "dual mode" TSPL / ESC/POS, but in label mode ESC/POS print commands are ignored: it just beeps |
| Status | ESC/POS `DLE EOT 1` (`10 04 01`) answers `0x16`: a usable "label received" check |
| Quirks | Paper runs about 2.2 mm off the head's centre; labels feed out upside down |

Details: [hardware.md](docs/hardware.md) · [protocol.md](docs/protocol.md) · [bluetooth.md](docs/bluetooth.md).

## Other platforms

The printer only needs a Bluetooth serial port and TSPL bytes, so **Linux, Windows, Android and even a web page** can print to it. The [Python example](examples/python/README.md) already prints from macOS, Linux and Windows with no driver, and [platforms.md](docs/platforms.md) explains how a full driver for each platform would work.

| Platform | Status |
|---|---|
| macOS | ✅ [Driver](macos/README.md) |
| macOS / Linux / Windows scripts | 🧪 [Python example](examples/python/README.md) |
| Linux (CUPS), Windows, Android, Web | 💡 [Help wanted](docs/platforms.md) |
| iOS / iPadOS | ❌ [Probably impossible](docs/platforms.md) (Bluetooth Classic restrictions) |

## Help make this the place for ZJ-5820 answers

You don't need to write code to help:

- **[Report your printer](CONTRIBUTING.md#report-your-printer)**: model, other brand names it's sold under, what worked. Every report fills a gap in the docs.
- **Answer an open question**: Bluetooth LE? TSPL `TEXT` and `BARCODE`? Status codes? See the *unknown* items in [hardware.md](docs/hardware.md) and [protocol.md](docs/protocol.md).
- **Port it** to Linux, Windows or Android: start with [platforms.md](docs/platforms.md).
- **Star the repository** so others searching for a ZJ-5820 driver can find it.

See [CONTRIBUTING.md](CONTRIBUTING.md).

## Repository layout

```
macos/              Bluetooth driver for Mac (Swift app + CUPS printer description)
docs/               Hardware, protocol, Bluetooth, other platforms, FAQ
examples/python/    Print over the Bluetooth serial port from any OS
tools/gen_ppd.py    Generates the printer description (label sizes, options)
```

## License

[MIT](LICENSE). Use it, fork it, port it.

<sub>Keywords: Zjiang ZJ-5820 driver, ZJ5820 Mac, ZJ-5820 Bluetooth, 58mm thermal label printer Mac Bluetooth, Bluetooth thermal printer macOS driver, TSPL Bluetooth, print labels from Mac over Bluetooth, BlueTooth Printer Mac.</sub>
