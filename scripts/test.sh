#!/bin/bash
# Is there really no H.264 in it, and does it show a page?   scripts/test.sh FOLDER
set -euo pipefail
. "$(dirname "$0")/common.sh"
folder=$(realpath "$1")
bad() { echo "FAILED $*"; exit 1; }
# How often a pattern is in a file. Reads all of it: "grep -q" would end the pipe early, and with pipefail that
# looks like "not found".
count() { strings -n 6 "$2" | grep -c -E "$1" || true; }
[ "$(count 'CWelsH264SVCEncoder|OpenH264 encoder' "$folder/libcef.so")" = 0 ] || bad "OpenH264 is in libcef.so"
[ "$(count '^(aac_decode_frame|h264_decode_frame|aacdec\.c|h264dec\.c)$' "$folder/libffmpeg.so")" = 0 ] || bad "FFmpeg's H.264 or AAC is in libffmpeg.so"
# Without the names of functions the line above would find nothing at all
[ "$(count '^ff_potoo_h264_decoder$' "$folder/libffmpeg.so")" != 0 ] || bad "libffmpeg.so has no names to look at"
found=$(find "$src/$out/obj" -name '*.o' \( -path '*/openh264/*' -o -name 'h264dec.o' -o -name 'aacdec*.o' \) 2>/dev/null)
[ -z "$found" ] || [ -n "${OLD_OBJECTS:-}" ] || bad "compiled: $found"
echo "ok     no H.264 or AAC inside"
[ "$(count 'libpotoo-codecs.so' "$folder/libffmpeg.so")" != 0 ] || bad "libffmpeg.so does not ask the runtime"
echo "ok     libffmpeg.so asks the runtime for them"

page=$(mktemp -d); trap 'kill -- -$browser 2>/dev/null; sleep 2; rm -rf "$page" || true' EXIT
echo '<title>wait</title><script>document.title = "works " + 6 * 7</script>' > "$page/test.html"
# The sandbox needs rights that a build machine does not give. Potoo's own tests check it.
setsid xvfb-run -a "$src/$out/cefsimple" --no-sandbox --disable-gpu --user-data-dir="$page/profile" --cache-path="$page/cache" \
    --remote-debugging-port=9377 --url="file://$page/test.html" > "$page/log" 2>&1 & browser=$!
for _ in $(seq 60); do
    sleep 1
    list=$(curl -s http://127.0.0.1:9377/json/list || true)
    if [[ $list == *'"works 42"'* ]]; then echo "ok     shows a page and runs its script"; exit 0; fi
done
tail -30 "$page/log"; bad "no page after a minute"
