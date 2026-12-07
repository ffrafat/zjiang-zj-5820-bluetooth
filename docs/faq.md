# ZJ-5820 FAQ

Short answers to the questions people search for. Details are in the other pages.

### My printer has a different brand name. Is it a ZJ-5820?
Many sellers rebrand it. See [Is this your printer?](hardware.md#is-this-your-printer) and compare with the [official product page](http://www.zjiang.com/en/init.php/product/index?id=81).

### Can I print to a Zjiang ZJ-5820 over Bluetooth from a Mac?
Yes. Install the [Mac driver](../macos/README.md): the printer then appears in every print dialog (⌘P) and prints over Bluetooth.

### The official ZJ-5820 driver doesn't see my printer. Why?
The official Mac driver is for USB only, and many units never show up over USB on a Mac. Bluetooth works with the Mac driver from this project.

### My Mac (or PC) says the printer is paired but "Not connected". Is that broken?
No. The printer only connects while a label is being sent.

### Is there a Windows or Linux driver for Bluetooth?
Not yet from this project. The [Python example](../examples/python/README.md) should print from both (reports welcome), and [platforms.md](platforms.md) explains how a full driver would work. Help is welcome.

### Can I print from an iPhone or iPad?
Probably not: iOS doesn't allow Bluetooth Classic serial connections to uncertified accessories. See [platforms.md](platforms.md).

### The printer just beeps and prints nothing.
You're sending ESC/POS (receipt printer commands) while the printer is in label mode, where it only prints TSPL. Zjiang sells it as "dual mode", but how to switch modes is still unknown. See [protocol.md](protocol.md).

### Labels print off-centre.
The paper runs about 2.2 mm off the centre of the print head. The Mac driver corrects for it and has an Alignment page for fine-tuning. See [hardware.md](hardware.md#print-head-and-paper-path).

### Labels come out upside down.
That's how the printer feeds: rotate the image 180° before sending. The Mac driver does this for you. See [protocol.md](protocol.md#orientation).

### The left or right edge of a 2-inch label never prints.
The head is 48 mm wide and sits off-centre, so about 43 mm of a 50.8 mm label is printable. That's the hardware.

### Can I use continuous 58 mm receipt paper?
Yes: use a 58 mm wide paper size (`GAP 0 mm,0 mm` in TSPL).

### What label sizes work?
Anything up to 58 mm wide. The Mac driver ships 18 common sizes (2 × 1 in, 2 × 3 in shipping, 50 × 30 mm, 40 × 30 mm…) plus custom sizes.

### Can two devices use the printer at once?
No, one connection at a time. Close the phone app before printing from a computer.

### Is this official?
No. It's an independent open-source project, not affiliated with or endorsed by Zjiang.
