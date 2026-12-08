# scan-canon-3010

Make the scanner of a **Canon PIXMA G3010** (G3000 series) work over Wi-Fi on
macOS (Apple Silicon), with plain SANE, without vendor drivers and without
Image Capture. Includes a small CLI that scans to a size-capped PDF.

Tested on macOS 15 (Sequoia), Apple Silicon, Homebrew, `sane-backends 1.4.0`.

## TL;DR

```sh
# 1. dependencies
brew install sane-backends libxml2 gnutls jpeg-turbo libpng libtiff

# 2. build + install the WSD backend, the CLI and the config
./install.sh

# 3. scan
scan-canon --list
scan-canon                 # color, 300 dpi, PDF <= 3 MB, opens in Preview
```

## Why a dedicated backend is needed

The G3010 is a **WSD (WS-Scan)** device over Wi-Fi. It is not what most guides
assume. These were measured against a real unit (`192.168.0.89`):

| Probe | Result | Meaning |
|---|---|---|
| BJNP scan `UDP 8610-8613` | closed, ICMP port-unreachable | not a `sane-pixma` (BJNP) scanner |
| eSCL `GET /eSCL/ScannerCapabilities` | `404` | no AirScan / Image Capture support |
| WS-Discovery `UDP 3702` | replies `wscn:ScanDeviceType` | it is a **WSD** scanner |
| `http://IP/wsd/scanservice.cgi` | `200` on WS-Scan requests | WSD Scan endpoint |

So `sane-pixma` will never see it, and macOS Image Capture / AirScan will never
see it either (those need eSCL). The backend that speaks its protocol is
**`sane-airscan` in WSD mode**.

`sane-airscan` upstream is Linux-oriented and pulls `avahi` for mDNS. On macOS
`avahi` is effectively Linux-only in Homebrew, so this repo builds
`sane-airscan` with mDNS disabled, vendoring only the small `avahi-common` event
loop it still needs.

## Requirements

- macOS on Apple Silicon (Intel should work but is untested).
- Xcode command line tools (`clang`).
- Homebrew with: `sane-backends libxml2 gnutls jpeg-turbo libpng libtiff`.
- The scanner and Mac on the same Wi-Fi/LAN (same VLAN, no client isolation).
- `~/.local/bin` on your `PATH` (the installer drops the CLI there).

## Install

```sh
brew install sane-backends libxml2 gnutls jpeg-turbo libpng libtiff
git clone https://github.com/vinimdcruz/scan-canon-3010.git
cd scan-canon-3010
./install.sh
```

`install.sh` builds the backend, copies it into the current
`sane-backends` `lib/sane` directory, enables `airscan` in `dll.conf`, keeps a
durable copy under `~/.local/share/sane-airscan`, and installs:

- `~/.local/bin/scan-canon`
- `~/.local/bin/reinstall-sane-airscan`

## Usage

```
scan-canon [--res 150|300|600] [--gray] [--intent Document|Photo]
           [--max-size 3M] [--lossless] [--png|--pdf]
           [--outdir DIR] [--no-open] [--list]
```

- `scan-canon` : color, 300 dpi, PDF capped at 3 MB, opens in Preview.
- `--list` : only verify the scanner is reachable.
- `--res 600` : maximum detail (slower, larger; the size cap still applies).
- `--intent Document|Photo` : hint the device's image processing for text or photos.
- `--gray` : grayscale (smaller files, crisp text).
- `--max-size N` : byte budget (accepts `K`/`M`/`G`), e.g. `--max-size 1M`.
- `--lossless` : embed the PNG losslessly (large; ~14 MB at 300 dpi).
- `--png` : save the raw PNG instead of a PDF.
- `--outdir DIR` : output directory (default `~/Documents/Scans`).
- `--no-open` : do not open the result.

Output goes to `~/Documents/Scans/scan-YYYYMMDD-HHMMSS.pdf` (or `.png`).

Tip: to get a one-click app, wrap the command with AppleScript:

```sh
osacompile -o "$HOME/Applications/Scan Canon G3010.app" \
  -e 'do shell script (system attribute "HOME") & "/.local/bin/scan-canon"'
```

## Quality vs file size (the "<= 3 MB" recipe)

The device delivers the scan as **JPEG**, so there is always one lossy step
coming from the printer itself. What you can control is the PDF step:

- PNG -> PDF via macOS `sips` re-encodes the image as **JPEG again** (a second
  lossy generation). That is the usual reason a scan "looks soft".
- This repo instead encodes **one** JPEG at a quality chosen to fit your size
  budget, then embeds it **without re-encoding** using `img2pdf`:

```sh
scanimage -d "$DEV" --resolution 300 --mode Color --format=png -o page.png
magick page.png -strip -sampling-factor 2x2 -define jpeg:extent=2900KB page.jpg
img2pdf --imgsize 300dpi page.jpg -o scan.pdf
```

`scan-canon` does exactly this, with an automatic quality search so the final
PDF stays under the budget (default 3,000,000 bytes). At 300 dpi color the
compression floor is around 700 KB, so budgets below that are not reachable at
300 dpi color (use `--gray` or `--res 150`); the script warns if it cannot hit
the target.

## How it works (and how to compile it yourself)

`build.sh` does the whole build. If you ever need to run the steps by hand, it:

1. clones `sane-airscan` at commit `9da18d88c88f542671b24fc0433dd7d69dcb0132`;
2. applies `patch/sane-airscan-macos.patch` (see below);
3. clones `avahi` (only `avahi-common` is used, to get its `simple_poll` loop);
4. compiles with `clang` and links a `.so` with `-install_name @rpath/...`.

The macOS fixes, and why each is needed:

- **Disable mDNS, keep the event loop.** `avahi-client` cannot be installed on
  macOS, but `sane-airscan` uses `avahi_simple_poll` from `avahi-common`. We
  compile in `airscan-mdns-disabled.c` (no-op mDNS) and *do* compile
  `avahi-common/{simple-watch,timeval,malloc}.c`. `airscan-mdns.c` is excluded.
- **`airscan.c` must be compiled explicitly.** It does not match the
  `airscan-*.c` glob (no hyphen) and it holds the `sane_airscan_*` entry points.
  Miss it and the SANE loader reports "unable to find `sane_airscan_init`".
- **Mach-O cannot use ELF symbol aliases.** Upstream aliases `sane_airscan_*`
  with `__attribute__((alias(...)))`, which is ELF-only. The patch adds real
  wrapper functions for `__APPLE__`.
- **`sys/endian.h` shim.** The macOS SDK only ships `<machine/endian.h>`, so
  `compat/sys/endian.h` maps the `le16toh`/`be32toh` family onto
  `libkern/OSByteOrder.h`.
- **`-D__APPLE_USE_RFC_3542`.** Exposes `IPV6_PKTINFO` / `IPV6_RECVPKTINFO`
  (used by the WSD discovery code), which macOS guards behind this macro.
- **`-D_DARWIN_C_SOURCE`** for the BSD/Darwin `netinet` definitions.
- **`-include airscan-macos-compat.h`.** Provides macOS shims for
  `socket(SOCK_CLOEXEC)`, `pipe2`, and `memrchr`, force-included everywhere.
- **SANE headers** come from `-I/opt/homebrew/include` (or
  `pkg-config --cflags sane-backends`) for `<sane/sane.h>`.

Manual one-liners (the same as `build.sh`):

```sh
CF="-O2 -pthread -fPIC -W -Wall -D_DARWIN_C_SOURCE -D__APPLE_USE_RFC_3542 \
 -I<sane-airscan> -Icompat -I<avahi> -I<avahi>/avahi-common -I/opt/homebrew/include \
 -DCONFIG_SANE_CONFIG_DIR=\"/opt/homebrew/etc/sane.d\" -include airscan-macos-compat.h \
 $(pkg-config --cflags libxml-2.0 gnutls libjpeg libpng libtiff-4 sane-backends)"
clang -dynamiclib -o libsane-airscan.1.so objs/*.o \
  $(pkg-config --libs libxml-2.0 gnutls libjpeg libpng libtiff-4) -lm \
  -install_name @rpath/libsane-airscan.1.so
```

The resulting `libsane-airscan.1.so` must export the prefixed entry points:

```sh
nm -gU libsane-airscan.1.so | grep sane_airscan_init   # must print a T symbol
```

## After `brew upgrade sane-backends`

A sane-backends upgrade recreates `lib/sane` and removes the backend. Reinstall:

```sh
reinstall-sane-airscan
```

## Troubleshooting

- **`scan-canon --list` says "Scanner not detected".** The printer is on but
  idle/asleep, on another VLAN, or client isolation is on. The CLI resolves the
  IP from the printer's Bonjour hostname each run, so a DHCP change is fine; make
  sure Bonjour/mDNS isn't blocked between them.
- **Image Capture / Preview "Scan" shows nothing.** Expected: the G3010 has no
  eSCL, and Image Capture only talks eSCL. Use `scan-canon` (PDF opens in
  Preview).
- **First scan after a while is slow.** The printer wakes up on the first
  request.
- **"unable to find `sane_airscan_init`".** The build skipped `airscan.c`, or the
  patch did not apply. Re-run `./install.sh` and check the `nm` command above.
- **Scan fails with a busy/HTTP error.** Another client may have an open WSD
  job; wait a moment and retry.

## Limitations

- Scans are capped by the printer's own JPEG. There is no lossless path from the
  hardware over WSD.
- No eSCL means no Image Capture / AirScan integration; this is a hard firmware
  limitation of the G3000 series.
- The macOS patch is pinned to one `sane-airscan` commit; moving to a newer
  upstream may require rebasing `patch/sane-airscan-macos.patch`.

## Credits

- [sane-airscan](https://github.com/alexpevzner/sane-airscan) by Alexander
  Pevzner (GPL-2.0-or-later), the backend that implements WSD/eSCL.
- [avahi](https://github.com/lathiat/avahi) `avahi-common` (LGPL-2.1) for the
  event loop.
- Prior community macOS portability work for sane-airscan, which informed the
  compat shims and the `avahi`-less build.

## License

MIT for this repository's scripts and glue; see `LICENSE`. The patch applies to
GPL-2.0-or-later code and is distributed under the same terms.
