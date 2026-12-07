# Printing to the ZJ-5820 over Bluetooth

Most guides, forum answers and even the official material say you can't print to this printer over Bluetooth from a computer, only over USB or from the phone app. You can: the printer is a plain Bluetooth serial port, and any computer that can open one can print to it.

## How the connection works

| | |
|---|---|
| Bluetooth type | **Classic** (BR/EDR), not Bluetooth LE |
| Profile | **Serial Port Profile (SPP)**, UUID `00001101-0000-1000-8000-00805F9B34FB` |
| Transport | RFCOMM, **channel 1** (also advertised by SDP) |
| Device name | `BlueTooth Printer` |
| Connections | One at a time |
| Data | Raw TSPL bytes, see [protocol.md](protocol.md) |

So printing is: pair, open the serial port, write the TSPL bytes, close. Nothing else is needed: no handshake, no login, no encryption beyond normal pairing.

## Why "Bluetooth printing doesn't work on a Mac"

Several things get in the way, and none of them is the printer:

1. **Wrong language.** Most "58 mm thermal printer" drivers send ESC/POS. The ZJ-5820 only prints TSPL, so it beeps and prints nothing.
2. **macOS printer drivers can't use Bluetooth.** On current macOS, printing runs in a locked-down system service, and macOS only lets an app the user approved talk to Bluetooth devices. A driver alone can't reach the printer; a small app running in your session has to. That is how the [Mac driver](../macos/README.md) works.
3. **Apple's built-in Bluetooth printer backend** exists (`bluetooth://` in CUPS) but repeatedly failed to connect to this printer in our tests.
4. **"Not connected" in Bluetooth settings** looks like a failure but is normal: the printer is only connected while something is printing.

## The serial port shortcut

Once paired, most systems also expose the printer as a serial port device. Writing TSPL bytes to it prints. This is the quickest way to experiment and works without any driver:

| System | Serial port |
|---|---|
| macOS | `/dev/cu.BlueToothPrinter` (appears after pairing) |
| Linux | `/dev/rfcomm0` after `sudo rfcomm bind 0 <printer address> 1` |
| Windows | An outgoing "Standard Serial over Bluetooth link" COM port (Bluetooth settings → More Bluetooth options → COM Ports) |

The [Python example](../examples/python/README.md) prints a test label through such a port.

## Tips

- **Pairing:** turn the printer on and look for `BlueTooth Printer`. macOS paired without a PIN; if asked, try `0000` or `1234`.
- **Asleep printer:** if nothing answers, press the feed button or turn the printer off and on.
- **Phone holding the connection:** close the phone app or turn its Bluetooth off.
- **Slow sends:** a 2 × 1 in label is about 10 KB and takes a second or two. Larger labels take longer; send in chunks no larger than the connection's MTU.
