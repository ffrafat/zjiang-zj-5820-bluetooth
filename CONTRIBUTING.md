# Contributing

This project wants to be the place people find when they're stuck with a ZJ-5820 (or a printer just like it). Reports, answers and code all help.

## Report your printer

[Open a printer report](https://github.com/ffrafat/zjiang-zj-5820-bluetooth/issues/new?template=printer-report.yml). Useful even if everything just worked:

- The name on the case and on the box, and where you bought it (the same printer is often sold under other names)
- The Bluetooth name it shows (`BlueTooth Printer`?)
- Your computer and system version
- What you tried and what happened: which labels, sizes, paper, which tool from this repository

## Ask or answer questions

Use [Discussions](https://github.com/ffrafat/zjiang-zj-5820-bluetooth/discussions) for questions and ideas, and [Issues](https://github.com/ffrafat/zjiang-zj-5820-bluetooth/issues) for bugs and printer reports.

Open questions we'd love answers to are marked *unknown* in [docs/hardware.md](docs/hardware.md) and [docs/protocol.md](docs/protocol.md).

## Experimenting with the printer

- Write down exactly what bytes you sent and what the printer did (printed, beeped, nothing, replied with…). Share failures too.
- Don't send configuration commands you found for other printers unless you accept the risk: some can change settings you can't easily change back. See [protocol.md](docs/protocol.md#dont-brick-it).

## Code

- **New platform?** Open an issue first saying what you're building, then a pull request. Put it in its own folder (`linux/`, `windows/`, `android/`, `web/`) with a README in the style of [macos/README.md](macos/README.md): install, use, limits, troubleshooting.
- **Mac driver:** see [macos/README.md](macos/README.md#build-from-source). Keep it working on macOS 13.
- **Docs:** mark what you tested on a real printer and what you didn't. Plain language, short sentences.
- Keep personal data (printer MAC addresses, names, emails) out of code, logs and screenshots.

By contributing you agree that your contribution is licensed under the [MIT License](LICENSE).
