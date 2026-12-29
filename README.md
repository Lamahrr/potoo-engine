# potoo-engine

Builds the browser engine of Potoo, a Linux browser: [CEF](https://github.com/chromiumembedded/cef) (Chromium)
with a few changes. All of it happens on GitHub: a new security release of CEF is found, built, tested and
published here without anybody's help.

- **`patches/`** `cef.patch` and `chromium.patch` keep the tabs in a CEF Views window real Chrome tabs, so extensions
  see them. `ffmpeg.patch` and `media.patch` let FFmpeg borrow H.264 and AAC from the Flatpak runtime.
- **`codecs/`** the code for that. No decoder or encoder for H.264 or AAC is ever compiled here.
- **`scripts/`** the steps. `next.py` chooses the version, `check-patches.py` tries the patches in seconds, then
  `prepare.sh`, `build.sh` (as often as it takes, every run goes on where the last one stopped), `pack.sh` and `test.sh`.
- **`.github/workflows/`** `daily.yml` looks for a new version, `build.yml` builds it, `pack.yml` packs and publishes it, `beta.yml` tries the patches
  on the version that comes next.

Which Chromium: Chrome's extended stable branch, because CEF gets fixes for it for eight weeks.

The result is a CEF folder like the official minimal one, under *Releases*. The patches are under the licences of the
files they change, everything else is GPL-3.0.
