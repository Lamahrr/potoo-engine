#!/bin/bash
# Compiles for at most MINUTES (default 290) and says in $GITHUB_OUTPUT whether it is "done" or has "more" to do.
set -uo pipefail
. "$(dirname "$0")/common.sh"
cd "$src" || exit 1
say "Build"
timeout --signal=INT --kill-after=300 "${MINUTES:-290}m" autoninja -C "$out" $targets
code=$?
case $code in
    0) state=done ;;
    124|137) state=more ;;
    *) say "Failed ($code)"; tail -c 6000 "$out/siso_output" 2>/dev/null; exit 1 ;;
esac
say "$state"
df -h / | tail -1; du -sh "$out"
echo "state=$state" >> "${GITHUB_OUTPUT:-/dev/null}"
