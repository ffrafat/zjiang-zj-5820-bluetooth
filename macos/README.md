<p align="center"><img src="../docs/icon.png" width="128" alt="ZJLabel icon"></p>

# Zjiang ZJ-5820 Bluetooth Driver for Mac (ZJLabel)

Print labels from **any Mac app** (⌘P) to a **Zjiang ZJ-5820** thermal label printer over **Bluetooth**.

The official Mac driver only works over USB, and many units never show up over USB at all. This driver adds the printer to macOS and talks to it over Bluetooth, the same way the phone apps do. Once set up, the ZJLabel app runs quietly in the background: you just print.

> **Unofficial.** Not affiliated with or endorsed by Zjiang. Tested on one ZJ-5820 with macOS 27 (Apple silicon). Use it at your own risk.

Part of the [ZJ-5820 Bluetooth project](../README.md): protocol notes, hardware facts and other platforms.

## Features

- Shows up as a normal printer: print PDFs, images, shipping labels and web pages with ⌘P.
- Labels come out **upright** and centred.
- Options in the print dialog (**Printer Features**): darkness, speed, paper type (gaps / black marks / continuous), image mode (sharp text or dithered photos), white-on-black, mirror, fine-tune offsets.
- 18 label sizes (2×1 in, 2×3 in shipping, 50×30 mm …), 58 mm continuous roll, and custom sizes.
- If the printer is off, asleep or connected to your phone, the label is **held and printed automatically** once it's reachable (for up to 30 minutes).
- Delivery check: after each label the app asks the printer for its status, and resends if the printer didn't answer.
- [Print API](#print-api-for-scripts-and-browser-extensions): scripts and browser extensions can print a PNG or PDF label without the print dialog.

## Install

1. Download `ZJLabel-x.y.z.zip` from [Releases](https://github.com/ffrafat/zjiang-zj-5820-bluetooth/releases), unzip it and move **ZJLabel.app** to Applications.
2. Open it. The app isn't notarized by Apple, so macOS blocks the first launch:
   open **System Settings → Privacy & Security**, scroll down and click **Open Anyway** next to ZJLabel.
3. When asked, **allow Bluetooth** access.
4. Turn the printer on and **pair it** in System Settings → Bluetooth (it's usually called *BlueTooth Printer*).
   Afterwards it may show as *Not connected*. That's normal: ZJLabel connects only while printing.
5. In the ZJLabel window, check the printer is selected, click **Set Up Printing**, then the printer button in the toolbar to print a test label.

After that you can close the window. ZJLabel keeps running in the background with no window or icon, starts by itself when you log in (System Settings → General → Login Items), and must be running for labels to print. Open it from Applications to change settings.

### Build from source

Requires Xcode 26 or later (for the Liquid Glass icon) on macOS 13 or later.

```bash
git clone https://github.com/ffrafat/zjiang-zj-5820-bluetooth.git
cd zjiang-zj-5820-bluetooth/macos
./build-app.sh
open dist
```

## Printing

Choose **ZJ-5820 Label** in any print dialog and set **Paper Size** to your labels. Settings under **Printer Features**:

| Option | Choices |
|---|---|
| Darkness | 1–15 (default 10) |
| Print Speed | 1–6 (default 2, sharpest) |
| Paper Type | Labels with gaps, labels with black marks, continuous roll |
| Gap / Mark Height | 1–10 mm |
| Label Orientation | Upright as it comes out, or upside down |
| Image Mode | Auto, Text (no dithering), Photo |
| White on Black, Mirror | On / Off |
| Fine-tune Horizontal / Vertical | ±3 mm for one print |

Defaults for label size, darkness, speed, paper and image mode are on ZJLabel's **Print Defaults** page.

**Continuous roll:** choose one of the *58 mm roll* sizes (or a 58 mm wide custom size) and the printer feeds by length instead of looking for gaps. Open the paper guides fully for the roll.

### Alignment

The paper path on the ZJ-5820 is about 2.2 mm off the centre of the print head; ZJLabel corrects for that. If your labels still print off-centre, open ZJLabel's **Alignment** page, print the alignment label and move it in 0.25 mm steps until the frame is centred. That correction applies to every print.

## Print API (for scripts and browser extensions)

ZJLabel also takes labels straight from other programs, with no print dialog, at `http://127.0.0.1:9159` (local only):

```bash
curl --data-binary @label.png "http://127.0.0.1:9159/print?image=Text&copies=1"
```

```bash
curl http://127.0.0.1:9159/status
```

- **POST /print**: the body is a PNG or JPEG (one pixel per printer dot: 406 × 203 pixels = 2 × 1 in) or a PDF (page size = label size). Options in the query: `copies`, `darkness` (0–15), `speed` (1–6), `image` (`Auto`, `Text`, `Photo`), `invert`. Anything not given uses the Print Defaults page.
- **GET /status**: whether a printer is set up, and whether ZJLabel is idle, printing or waiting for the printer.
- Web pages can't use it: requests from a website are refused. Browser extensions and local programs can.

## Limits

- The print head is 48 mm wide and the labels sit off-centre under it, so about **43 mm** of a 2 in label is printable (about 4 mm blank at each side). That's the hardware.
- Bluetooth Classic only (the printer's serial port profile). Bluetooth LE isn't used.
- The printer can't report paper-out or jams, so ZJLabel can only confirm that the printer received a label.
- Only one device can be connected to the printer at a time. If your phone holds the connection, the label waits.

## Troubleshooting

- **Nothing prints, "ZJ-5820 not reachable" notification:** turn the printer on, or disconnect the phone app. Waiting labels print by themselves (they're kept for 30 minutes, even across a restart).
- **Nothing prints, no notification:** ZJLabel isn't running. Open it, and make sure *Open at login* is on, on its Printer page.
- **"Bluetooth access: denied":** System Settings → Privacy & Security → Bluetooth → turn on ZJLabel.
- **After updating the app, printing stops:** macOS asks for Bluetooth access again for each new unsigned build. Open ZJLabel and allow it.
- **Log:** ZJLabel → About → Show Log (`~/Library/Logs/ZJLabel/ZJLabel.log`).

## How it works

```
any app ──⌘P──▶ macOS printing (CUPS queue "ZJ-5820 Label", PDF)
        ──▶ socket://127.0.0.1:9158 ──▶ ZJLabel.app (running in the background)
        ──▶ render at 203 dpi, 1-bit, rotate 180°, TSPL commands
        ──▶ Bluetooth RFCOMM (serial port) ──▶ printer
```

- The printer runs in **TSPL label mode**. It ignores ESC/POS print commands (it just beeps), but it does answer the ESC/POS status query `DLE EOT 1`, which ZJLabel uses as a delivery check.
- Each label is sent as `SIZE`, `GAP`/`BLINE`, `DIRECTION 1`, `DENSITY`, `SPEED`, `CLS`, `BITMAP` (1 = white), `PRINT`.
- The printer description (`Resources/ZJ5820-Label.ppd`) is generated by [`tools/gen_ppd.py`](../tools/gen_ppd.py) (run from the repository root). Edit sizes and options there.
- The full protocol is in [docs/protocol.md](../docs/protocol.md).
- `ZJLabel --render file.pdf out.png [ZJDarkness=12 …]` writes a preview of exactly what would print.
- The icon is a layered Liquid Glass icon (`Resources/AppIcon.icon`, editable in Icon Composer).
- macOS only lets an app you approved use Bluetooth, which is why a small app has to run in your session: printer drivers run inside the locked-down printing system and can't.
- Local builds: `SIGN_ID="Apple Development: …" ./build-app.sh` signs your own copy with a stable identity so the Bluetooth permission survives rebuilds; the release zip stays ad-hoc signed.

## Uninstall

ZJLabel → Printer → **Remove Printer…**, then About → **Quit ZJLabel**, and delete the app. Logs are in `~/Library/Logs/ZJLabel`.

## License

[MIT](../LICENSE)
