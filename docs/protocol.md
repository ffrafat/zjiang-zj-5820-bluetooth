# Zjiang ZJ-5820: command protocol (TSPL)

Everything here was worked out by sending bytes to a real ZJ-5820 over Bluetooth and watching what came out. There is no official documentation for this printer's Bluetooth mode.

## Summary

- The printer speaks **TSPL**, the label language used by TSC-compatible label printers. Lines end in `\r\n`.
- It **ignores ESC/POS print commands** (the receipt-printer language): it just beeps. This is why generic "58 mm thermal printer" ESC/POS apps and drivers print nothing. Zjiang lists the printer as "dual mode" (TSPL and ESC/POS), so there is probably a receipt mode; how to switch to it is *unknown*. Everything here is for the label (TSPL) mode the printer was in.
- It **does answer the ESC/POS status query** `DLE EOT 1`, which makes a handy "did the printer get it?" check.
- Bytes are the same over Bluetooth and USB as far as we know (USB not re-tested by this project).

## A complete label

This prints one 50.8 × 25.4 mm (2 × 1 in) label. `<bitmap>` is 48 × 203 = 9744 raw bytes (see below).

```
SIZE 50.8 mm,25.4 mm
GAP 2 mm,0 mm
DIRECTION 1
REFERENCE 0,0
DENSITY 10
SPEED 2
CLS
BITMAP 0,0,48,203,0,<bitmap>
PRINT 1,1
```

`SIZE` to `SPEED` are set once per job. Then each page is `CLS`, `BITMAP`, `PRINT`.

## Commands that work

| Command | Meaning | Notes |
|---|---|---|
| `SIZE w mm,h mm` | Label size | One decimal is fine (`50.8 mm`) |
| `GAP g mm,0 mm` | Labels separated by gaps of `g` mm | `GAP 0 mm,0 mm` = continuous roll |
| `BLINE b mm,0 mm` | Labels separated by black marks | Not tested on real black-mark paper |
| `DIRECTION 1` | Print direction | See [Orientation](#orientation) |
| `REFERENCE 0,0` | Origin | |
| `DENSITY n` | Darkness, 0–15 | 10 is a good default |
| `SPEED n` | Print speed | 2 gives the sharpest results; the Mac driver allows 1–6 |
| `CLS` | Clear the image buffer | Before every page |
| `BITMAP x,y,wb,h,0,<data>` | Raw 1-bit image | See below |
| `PRINT 1,n` | Print the page `n` times | |

Not tested yet (help wanted): `TEXT`, `BARCODE`, `QRCODE`, `BOX`, `BAR`, `FEED`, `HOME`, `SELFTEST`, `~!T` and other TSPL status/info commands. Built-in fonts and barcodes would make a much smaller and faster driver than bitmaps.

## The bitmap

`BITMAP x,y,wb,h,mode,<data>`

- `wb` = width in **bytes**. The Mac driver always sends the full head: 384 dots = **48 bytes** per row.
- `h` = height in dots (rows). At 203 dpi, mm × 203 / 25.4.
- `mode 0` = overwrite.
- `<data>` = `wb × h` raw bytes, row after row, most significant bit = leftmost dot.
- **Polarity: bit 1 = white (no heat), bit 0 = black.** Start from all `0xFF` and clear bits to draw.
- After the data comes `\r\n`, then the next command.

### Placing the label under the head

The paper is not centred under the head: its middle runs under head dot **209.5**. To print a label image of width `w` dots centred on the paper, put its left edge at head dot `209.5 − (w − 1) / 2`. See [hardware.md](hardware.md#print-head-and-paper-path).

### Orientation

With `DIRECTION 1`, bitmap row 0 comes out of the printer first, so the label reads upside down as it comes out. To get it upright, rotate the image 180° before sending: label pixel `(x, y)` goes to head dot `right − x`, row `h − 1 − y`, where `right = round(209.5 + (w − 1) / 2)`.

The Mac driver's [`Render.swift`](../macos/Sources/ZJLabel/Render.swift) (`func tspl`) does exactly this, and also applies alignment offsets and mirroring.

## Dithering

The head only does black or white. For text and line art use a plain threshold (the Mac driver uses luminance < 140 = black). For photos, error diffusion looks far better: the Mac driver uses Atkinson for mid-tones in "Auto" mode and Floyd–Steinberg in "Photo" mode.

## Delivery check: `DLE EOT 1`

Send the three bytes `10 04 01` after a job. The printer answers with one byte once it has processed what came before:

| Reply | Meaning |
|---|---|
| `0x16` | Seen after every successful print so far |
| Other values | *Unknown*: please report what you see and when |
| No reply within ~8 s | The printer didn't get the job (it was asleep, out of range, or the connection dropped). Resend |

The reply only says the printer *received* the data. The ZJ-5820 can't tell whether paper ran out.

## Things that don't work

- ESC/POS printing (`ESC @`, raster `GS v 0`, text): the printer beeps and prints nothing.
- Treating it as a receipt printer in macOS or Windows "Generic / Text" drivers: same reason.

## Don't brick it

Some TSPL printers have configuration commands that change the Bluetooth name, baud rate or switch between label and receipt mode. They have **not** been tested on the ZJ-5820, and a wrong setting could leave the printer unusable. If you experiment, write down what you sent and share it in an issue, good or bad.
