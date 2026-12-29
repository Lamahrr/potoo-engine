#!/bin/bash
# Hands the work over to the next machine.   scripts/state.sh save-source|load-source|save-out|load-out
# posix: keeps the times exact, otherwise the build would start from the beginning.
set -euo pipefail
. "$(dirname "$0")/common.sh"
cd "$root"
case $1 in
    save-source) tar --format=posix -C "$build" --exclude=chromium/src/out -cf - chromium depot_tools | zstd -q -f -T0 -3 -o source.tar.zst ;;
    save-out) tar --format=posix -C "$src" -cf - out | zstd -q -f -T0 -3 -o out.tar.zst ;;
    load-source) mkdir -p "$build"; zstd -q -dc source.tar.zst | tar -C "$build" -xf -; rm source.tar.zst
        "$src/build/install-build-deps.sh" --no-prompt --no-chromeos-fonts --no-arm --no-syms > deps.log 2>&1 || { tail -40 deps.log; exit 1; } ;;
    load-out) zstd -q -dc out.tar.zst | tar -C "$src" -xf -; rm out.tar.zst ;;
    *) echo "Unknown: $1"; exit 1 ;;
esac
ls -lh ./*.tar.zst 2>/dev/null || true
df -h / | tail -1
