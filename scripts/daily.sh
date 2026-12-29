#!/bin/bash
# Starts a build when there is a newer CEF. Fails (and so sends a mail) when somebody has to look at it.
set -euo pipefail
cd "$(dirname "$0")/.."
built=$(gh release list --limit 100 --json tagName -q '.[].tagName' | sed -n 's/^cef-//p')
[ -n "$built" ] || { echo "Nothing built yet, the first build is started by hand"; exit 0; }
next=$(python3 scripts/next.py $built)
[ -n "$next" ] || { echo "Up to date"; exit 0; }
echo "New: CEF $next"
runs=$(gh run list --workflow build.yml --limit 50 --json displayTitle,status,conclusion)
if jq -e 'any(.[]; .status != "completed")' <<< "$runs" > /dev/null; then echo "A build is running"; exit 0; fi
failed=$(jq --arg title "CEF $next" '[.[] | select(.displayTitle == $title and .conclusion != "success")] | length' <<< "$runs")
[ "$failed" -lt 2 ] || { echo "::error::CEF $next failed $failed times"; exit 1; }
python3 scripts/check-patches.py "$next" || { echo "::error::The patches need work for CEF $next"; exit 1; }
gh workflow run build.yml -f version="$next"
