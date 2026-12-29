#!/bin/bash
# Loads the source code of a CEF version, changes it for Potoo and writes the build files.
#   scripts/prepare.sh 158.0.7
set -euo pipefail
. "$(dirname "$0")/common.sh"
version=$1
read -r commit branch < <(python3 "$root/scripts/next.py" --source "$version")
say "CEF $version: branch $branch, commit $commit"
mkdir -p "$build"
curl -sSf --retry 5 -o "$build/automate-git.py" "https://raw.githubusercontent.com/chromiumembedded/cef/$commit/tools/automate/automate-git.py"
python3 "$build/automate-git.py" --download-dir="$build" --branch="$branch" --checkout="$commit" \
    --no-chromium-history --no-debug-build --x64-build --no-build --no-distrib > "$build/sync.log" 2>&1 || { tail -60 "$build/sync.log"; exit 1; }
"$build/depot_tools/ensure_bootstrap"   # The gn and autoninja in there need it
rm -rf "$build/cef"   # A second copy, the one that counts is in chromium/src/cef

say "Potoo's changes"
cd "$src"
patch -d cef -p1 -N < "$root/patches/cef.patch"

say "CEF's own changes and the build files"
"$src/build/install-build-deps.sh" --no-prompt --no-chromeos-fonts --no-arm --no-syms > "$build/deps.log" 2>&1 || { tail -40 "$build/deps.log"; exit 1; }
patch -p1 -N < "$root/patches/media.patch"
patch -d third_party/ffmpeg -p1 -N < "$root/patches/ffmpeg.patch"
cp "$root"/codecs/{potoo_codecs.h,libavcodec_potoo.c} third_party/ffmpeg/libavcodec/

mkdir -p "$out"
export GN_OUT_CONFIGS=Release_GN_x64 GN_DEFINES="is_official_build=true use_sysroot=true symbol_level=0 chrome_pgo_phase=0 is_component_ffmpeg=true proprietary_codecs=true ffmpeg_branding=Chromium media_use_openh264=false"
(cd cef && python3 tools/gclient_hook.py) > "$build/hook.log" 2>&1 || { tail -80 "$build/hook.log"; exit 1; }
# After CEF's own patches, which touch some of the same files
patch -p1 -N < "$root/patches/chromium.patch"
cat "$out/args.gn"
grep -qx 'ffmpeg_branding="Chromium"' "$out/args.gn" && grep -qx 'media_use_openh264=false' "$out/args.gn" || { echo "The settings without H.264 did not arrive"; exit 1; }
path=$(gn path "$out" //cef:cefsimple //third_party/openh264:encoder)
[[ $path == "No non-data paths found"* ]] || { echo "OpenH264 would be built in: $path"; exit 1; }

say "Leave out what the build never reads"
for dir in third_party/blink/web_tests chrome/test/data content/test/data media/test/data; do
    [ -d $dir ] && find $dir -type f -regextype posix-extended ! -regex '.*\.(gn|gni|grd|grdp|gyp|isolate|pydeps|py|list|filelist)' -delete
done
rm -rf .git third_party/{devtools-frontend/src,jetstream/main,jetstream/v3.0,catapult,litert/src,tflite/src,crossbench-web-tests}/.git
du -sh "$build"
