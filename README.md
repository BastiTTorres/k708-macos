# K708 for macOS

**English** · [Español](README.es.md)

Native macOS app that puts **pictures and animated GIFs on the screen of the Redragon K708 Pro** keyboard
(`320f:511b`), no Windows needed.

![App window with the preview and the gallery](docs/captura.png)

- Animated preview with the real size and colours of the screen (240 × 135).
- Four ways to fit the image, including automatic trimming of empty borders, plus a background colour.
- Gallery to go back to an earlier image with one click.
- A command-line tool is included too.

The app, the command-line tool and the technical notes are in Spanish. This page gives the Spanish label of each button
you need.

## Before you use it

> **Experimental, unofficial project, not affiliated with Redragon. Use it at your own risk.**

- **The image currently on the keyboard is lost** when you upload another one. There is no known way to read it or back
  it up.
- It has only been tested on **one keyboard**, with firmware 1.03, over the cable. GIFs of up to 59 frames, the app's
  maximum, have been tested.
- Uploading an image also changes the screen settings and **sets the keyboard's clock**.
- A copy of the settings is saved, but **the program cannot restore it**: it is only a record.
- An interrupted upload can leave the screen half written. Do not unplug the cable while it runs.
- It is not known whether the image is stored in flash memory, so avoid unnecessary uploads.
- It sends no firmware or key-mapping commands.

## Installation

The app is built for macOS 13 or later, but it has only been tested on macOS 26 with Apple Silicon.

### Download (Apple Silicon)

1. Get `K708-<version>-arm64.zip` and its `.sha256` from
   [Releases](https://github.com/BastiTTorres/k708-macos/releases).
2. Check the download with `shasum -a 256 -c K708-*-arm64.zip.sha256`, unzip it and move `K708.app` to Applications.
3. Open it. **It is not notarized by Apple**, so macOS will block it the first time: go to System Settings › Privacy &
   Security and click “Open Anyway”. You do not need to turn Gatekeeper off. If you would rather not trust a binary that
   is not notarized, build it yourself.

### Build

You need the Command Line Tools (`xcode-select --install`). Tested with Swift 6.3.

```sh
git clone https://github.com/BastiTTorres/k708-macos.git
cd k708-macos
make app
open build/K708.app
```

### First use

Connect the keyboard with its cable and set the 2.4G/OFF/BT switch to OFF. The app will ask for **Input Monitoring**
(«Dar permiso…»): turn it on and open the app again.

After updating or rebuilding, the earlier permission stops working even though **K708 still looks enabled in the list**,
because the app is signed locally. Remove it with **−**, click «Dar permiso…» in the app, turn it on and open the app
again.

Then choose a file («Elegir archivo…») and upload it («Subir al teclado…»). If the keyboard still shows the clock
afterwards, pick the image view with the knob.

## Privacy

macOS groups the screen channel with the keyboard, which is why it requires that permission. Opening it also delivers
key reports: the program discards them by their identifier, clears the buffer, and never stores or shows them. It does
not open the keyboard exclusively and does not use the network.

The app keeps the gallery, and a copy of the keyboard settings from before each upload, in
`~/Library/Application Support/K708`.

## Command line

`read` and `upload` need **Input Monitoring** for the terminal app you use. That permission covers everything you run in
it; you can remove it when you are done.

```sh
swift build
.build/debug/k708 list                                       # lists devices without opening the keyboard
.build/debug/k708 read --save backup.json                    # reads settings and battery
.build/debug/k708 preview anim.gif preview.gif --fit trim    # preview, no keyboard needed

# WRITES to the keyboard. The backup must match its current state. REEMPLAZAR means "replace".
.build/debug/k708 upload anim.gif --fit trim --background 1a1a2e --backup backup.json --confirm REEMPLAZAR
```

## How it works

- One packet in flight at a time, and every reply is checked.
- Only one process can use the keyboard at a time.
- The settings are read back before the command that could erase the image.
- It stops at the first error, except for a missing reply to the command that prepares the screen, which the official
  app does not wait for either. It never retries.

The protocol, the tests and what is still unknown are in [docs/plan-primera-imagen.md](docs/plan-primera-imagen.md) (in
Spanish).

| Folder | Contents |
|---|---|
| `Sources/K708Core` | Packets, settings, image conversion and upload plan. No hardware access |
| `Sources/K708HID` | Communication with the keyboard (IOKit) |
| `Sources/K708App` | SwiftUI app |
| `Sources/k708` | Command-line tool |
| `capturas` | Replies saved during testing, with no key data |
| `k708probe.c` | First prototype, read-only |

`make test` runs the tests, which do not need a keyboard.

## Current limitations

- It only works over the cable and with model `320f:511b`, not with the 2.4G receiver or Bluetooth.
- Up to 59 frames. Longer GIFs are sampled evenly.
- One frame interval for the whole animation, and GIFs of up to 4096 × 4096.
- Animated `.webp` files show as a still image.
- The image on the keyboard cannot be read, and the settings cannot be restored from a copy.
- The clock's day of the week has not been checked on a Sunday.
- The binary is not notarized and is for Apple Silicon only. Building on Intel has not been tested.

## License and credits

The code is under the [MIT](LICENSE) license.

The protocol is based on the documentation of [PeriHub](https://github.com/hex-dump/perihub) (MIT). The other sources
consulted are listed in the technical notes, and the licenses in [THIRD-PARTY.md](THIRD-PARTY.md).
