#!/bin/bash
# Puts the finished build into result/potoo-cef-VERSION.tar.xz, laid out like the CEF the cef crate downloads.
#   scripts/pack.sh 158.0.7
set -euo pipefail
. "$(dirname "$0")/common.sh"
name=potoo-cef-$1
cd "$src/cef"
rm -rf binary_distrib && mkdir binary_distrib
python3 tools/make_distrib.py --output-dir="$PWD/binary_distrib" --allow-partial --ninja-build --x64-build --minimal \
    --no-archive --no-docs --no-symbols --distrib-subdir=potoo > "$build/distrib.log" 2>&1 || { tail -40 "$build/distrib.log"; exit 1; }
from=$(ls -d "$PWD"/binary_distrib/*potoo*)
result=$root/result; rm -rf "$result"; mkdir -p "$result/$name"
cp -r "$from"/{include,cmake,libcef_dll,CMakeLists.txt,LICENSE.txt} "$result/$name/"
[ -f "$from/CREDITS.html" ] && cp "$from/CREDITS.html" "$result/$name/"
cp -r "$from"/Release/. "$from"/Resources/. "$result/$name/"
cp "$src/$out/libffmpeg.so" "$result/$name/"
"$root/scripts/test.sh" "$result/$name"
say "Pack"
tar -C "$result" --sort=name --owner=0 --group=0 -c "$name" | xz -T0 -6 > "$result/$name.tar.xz"
rm -rf "${result:?}/$name"
(cd "$result" && sha256sum "$name.tar.xz" | tee "$name.tar.xz.sha256")
ls -lh "$result"
