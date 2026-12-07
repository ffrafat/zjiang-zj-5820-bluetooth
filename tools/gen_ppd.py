#!/usr/bin/env python3
"""Generate macos/Resources/ZJ5820-Label.ppd: label sizes for the 58 mm ZJ-5820 plus print-dialog options.

The app reads the same option keywords from each job (Sources/ZJLabel/Render.swift, struct Options),
so keep the defaults here and there in sync. Run from the repo root: python3 tools/gen_ppd.py
"""
import sys

DPI = 203
HEAD_DOTS = 384                 # 48 mm print head
PATH_CENTER = 209.5             # head dot under the centre of the paper path (calibrated 2026-12-07)

# (keyword, label, width_mm, height_mm). Widths up to 58 mm fit the paper path.
SIZES = [
    # Die-cut labels (gap between labels). Inch sizes use Adobe names, metric ones mm names.
    ("w144h72",   "2 x 1 in (50.8 x 25.4 mm)",    50.8, 25.4),
    ("w144h90",   "2 x 1.25 in",                  50.8, 31.75),
    ("w144h144",  "2 x 2 in",                     50.8, 50.8),
    ("w144h216",  "2 x 3 in (shipping)",          50.8, 76.2),
    ("w144h288",  "2 x 4 in",                     50.8, 101.6),
    ("w108h72",   "1.5 x 1 in",                   38.1, 25.4),
    ("50x20mm",   "50 x 20 mm",  50, 20),
    ("50x30mm",   "50 x 30 mm",  50, 30),
    ("50x40mm",   "50 x 40 mm",  50, 40),
    ("50x80mm",   "50 x 80 mm",  50, 80),
    ("40x20mm",   "40 x 20 mm",  40, 20),
    ("40x30mm",   "40 x 30 mm",  40, 30),
    ("40x40mm",   "40 x 40 mm",  40, 40),
    ("30x20mm",   "30 x 20 mm",  30, 20),
    # Continuous 58 mm roll (no gaps): the bridge switches to continuous feed for any 58 mm wide page.
    ("Roll58x30mm",  "58 mm roll, 30 mm long",  58, 30),
    ("Roll58x50mm",  "58 mm roll, 50 mm long",  58, 50),
    ("Roll58x100mm", "58 mm roll, 100 mm long", 58, 100),
    ("Roll58x200mm", "58 mm roll, 200 mm long", 58, 200),
]

def pt(mm): return mm * 72 / 25.4

def margin_pt(width_mm):
    """Symmetric side margin so content stays centred and within the print head."""
    w_dots = width_mm * DPI / 25.4
    overhang = PATH_CENTER + w_dots / 2 - HEAD_DOTS   # label beyond the head's far end
    near = w_dots / 2 - PATH_CENTER                    # label beyond the head's near end
    m_dots = max(0.0, overhang, near)
    return m_dots * 72 / DPI

def pick(key, text, default, choices, order=20):
    out = [f'*OpenUI *{key}/{text}: PickOne', f'*OrderDependency: {order} AnySetup *{key}', f'*Default{key}: {default}']
    for k, label in choices:
        out.append(f'*{key} {k}/{label}: ""')
    out.append(f'*CloseUI: *{key}')
    return out

L = [
    '*PPD-Adobe: "4.3"', '*FormatVersion: "4.3"', '*FileVersion: "1.1"', '*LanguageVersion: English',
    '*LanguageEncoding: ISOLatin1', '*PCFileName: "ZJ5820L.PPD"', '*Manufacturer: "Zjiang"',
    '*Product: "(ZJ-5820)"', '*ModelName: "Zjiang ZJ-5820 Label Bluetooth"',
    '*ShortNickName: "ZJ-5820 Label"', '*NickName: "Zjiang ZJ-5820 Label via ZJLabel app"',
    '*PSVersion: "(3010.000) 0"', '*LanguageLevel: "3"', '*ColorDevice: False', '*DefaultColorSpace: Gray',
    '*FileSystem: False', '*Throughput: "1"', '*LandscapeOrientation: Plus90', '*TTRasterizer: Type42',
    '*% Jobs are handed to the ZJLabel app as PDF; it rasterises and prints over Bluetooth.',
    '*cupsFilter2: "application/vnd.cups-pdf application/pdf 0 -"',
    '*cupsManualCopies: False', '*cupsVersion: 2.3', '',
    '*OpenUI *PageSize/Label Size: PickOne', '*OrderDependency: 10 AnySetup *PageSize', '*DefaultPageSize: w144h72',
]
for k, label, w, h in SIZES:
    L.append(f'*PageSize {k}/{label}: "<</PageSize[{pt(w):.2f} {pt(h):.2f}]>>setpagedevice"')
L += ['*CloseUI: *PageSize', '',
      '*OpenUI *PageRegion: PickOne', '*OrderDependency: 10 AnySetup *PageRegion', '*DefaultPageRegion: w144h72']
for k, label, w, h in SIZES:
    L.append(f'*PageRegion {k}/{label}: "<</PageSize[{pt(w):.2f} {pt(h):.2f}]>>setpagedevice"')
L += ['*CloseUI: *PageRegion', '', '*DefaultImageableArea: w144h72']
for k, label, w, h in SIZES:
    m = margin_pt(w)
    L.append(f'*ImageableArea {k}/{label}: "{m:.2f} 0 {pt(w) - m:.2f} {pt(h):.2f}"')
# Custom sizes (macOS: Paper Size > Manage Custom Sizes). Width up to the 58 mm paper path, length
# up to 457 mm (the vendor driver's limit). Side margins are the 58 mm worst case so content always fits.
cm = margin_pt(58)
L += ['', f'*HWMargins: {cm:.2f} 0 {cm:.2f} 0', f'*MaxMediaWidth: "{pt(58):.2f}"', '*MaxMediaHeight: "1296"',
      '*CustomPageSize True: "pop pop pop <</PageSize[5 -2 roll]/ImagingBBox null>>setpagedevice"',
      f'*ParamCustomPageSize Width: 1 points {pt(15):.2f} {pt(58):.2f}',
      f'*ParamCustomPageSize Height: 2 points {pt(10):.2f} 1296',
      '*ParamCustomPageSize WidthOffset: 3 points 0 0', '*ParamCustomPageSize HeightOffset: 4 points 0 0',
      '*ParamCustomPageSize Orientation: 5 int 0 0']
L += ['', '*DefaultPaperDimension: w144h72']
for k, label, w, h in SIZES:
    L.append(f'*PaperDimension {k}/{label}: "{pt(w):.2f} {pt(h):.2f}"')
L += ['', '*OpenUI *Resolution/Resolution: PickOne', '*OrderDependency: 10 AnySetup *Resolution',
      '*DefaultResolution: 203dpi', '*Resolution 203dpi/203 dpi: "<</HWResolution[203 203]>>setpagedevice"',
      '*CloseUI: *Resolution', '']

L += pick('ZJDarkness', 'Darkness', '10', [(str(i), f'{i}' + (' (lightest)' if i == 1 else ' (darkest)' if i == 15 else '')) for i in range(1, 16)])
L += pick('ZJSpeed', 'Print Speed', '2', [(str(i), f'{i}' + (' (slowest, sharpest)' if i == 1 else ' (fastest)' if i == 6 else '')) for i in range(1, 7)])
L += pick('ZJMediaType', 'Paper Type', 'Gap', [('Gap', 'Labels with gaps'), ('BlackMark', 'Labels with black marks'), ('Continuous', 'Continuous roll (automatic for 58 mm roll sizes)')])
L += pick('ZJGap', 'Gap / Mark Height', '2', [(str(i), f'{i} mm') for i in range(1, 11)])
L += pick('ZJOutput', 'Label Orientation', 'Upright', [('Upright', 'Upright as it comes out'), ('Inverted', 'Upside down as it comes out')])
L += pick('ZJImage', 'Image Mode', 'Auto', [('Auto', 'Auto (sharp text, dithered photos)'), ('Text', 'Text and line art (no dithering)'), ('Photo', 'Photo (full dithering)')])
L += pick('ZJInvert', 'White on Black', 'False', [('False', 'Off'), ('True', 'On')])
L += pick('ZJMirror', 'Mirror', 'False', [('False', 'Off'), ('True', 'On')])
offs = [(f'{v:+.1f}'.replace('+', 'p').replace('-', 'm').replace('.', '_'), f'{v:+.1f} mm' if v else '0 mm') for v in [x / 2 for x in range(-6, 7)]]
L += pick('ZJOffsetX', 'Fine-tune Horizontal (+ = right)', 'p0_0', offs)
L += pick('ZJOffsetY', 'Fine-tune Vertical (+ = down)', 'p0_0', offs)
L += ['', '*DefaultFont: Courier', '*Font Courier: Standard "(002.004S)" Standard ROM',
      '*Font Helvetica: Standard "(001.006S)" Standard ROM', '']

open(sys.argv[1] if len(sys.argv) > 1 else 'macos/Resources/ZJ5820-Label.ppd', 'w', encoding='latin-1').write('\n'.join(L))
