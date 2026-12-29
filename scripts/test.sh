#!/bin/bash
# Is there really no H.264 in it, and does it show a page?   scripts/test.sh FOLDER
set -euo pipefail
. "$(dirname "$0")/common.sh"
folder=$(realpath "$1")
bad() { echo "FAILED $*"; exit 1; }
# Names that are only in the encoder of OpenH264 and in FFmpeg's own decoders
if strings -n 6 "$folder/libcef.so" | grep -m1 -E 'CWelsH264SVCEncoder|\[OpenH264\]'; then bad "OpenH264 is in libcef.so"; fi
if strings -n 6 "$folder/libffmpeg.so" | grep -m1 -E 'Reinit context to|non-existing PPS|SBR was found before'; then bad "FFmpeg's H.264 or AAC is in libffmpeg.so"; fi
if find "$src/$out/obj" \( -path '*openh264*' -o -name 'h264dec.o' -o -name 'aacdec*.o' \) -name '*.o' 2>/dev/null | grep -m1 .; then bad "H.264 was compiled"; fi
echo "ok     no H.264 or AAC inside"
strings "$folder/libffmpeg.so" | grep -q libpotoo-codecs.so || bad "libffmpeg.so does not ask the runtime"
echo "ok     libffmpeg.so asks the runtime for them"

page=$(mktemp -d); trap 'kill $! 2>/dev/null; rm -rf "$page"' EXIT
echo '<title>wait</title><script>document.title = "works " + 6 * 7</script>' > "$page/test.html"
# The sandbox needs rights that a build machine does not give. Potoo's own tests check it.
xvfb-run -a "$src/$out/cefsimple" --no-sandbox --disable-gpu --user-data-dir="$page/profile" --cache-path="$page/cache" \
    --remote-debugging-port=9377 --url="file://$page/test.html" > "$page/log" 2>&1 &
for _ in $(seq 60); do
    sleep 1
    if curl -s http://127.0.0.1:9377/json/list | grep -q '"works 42"'; then echo "ok     shows a page and runs its script"; exit 0; fi
done
tail -30 "$page/log"; bad "no page after a minute"
