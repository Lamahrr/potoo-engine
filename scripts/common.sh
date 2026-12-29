# Paths and settings for the other scripts
root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
build=${BUILD_DIR:-$root/build}
src=$build/chromium/src
out=${OUT_DIR:-out/Release_GN_x64}
export PATH=$build/depot_tools:$PATH DEPOT_TOOLS_UPDATE=0 DEPOT_TOOLS_METRICS=0
targets="cefsimple chrome_sandbox"
say() { echo "=== $(date '+%H:%M') $*"; }

# The free machines are full of things this build does not need.
make_room() {
    [ -n "${GITHUB_ACTIONS:-}" ] || return 0
    sudo rm -rf /usr/local/lib/android /usr/local/.ghcup /opt/ghc /usr/share/dotnet /usr/lib/dotnet /usr/share/swift \
        /opt/hostedtoolcache /usr/lib/google-cloud-sdk /usr/local/julia* /usr/lib/jvm /opt/microsoft /opt/google
    sudo docker image prune -af > /dev/null 2>&1 || true
    # Linking needs more memory than the machine has
    sudo fallocate -l 16G /swap-build && sudo chmod 600 /swap-build && sudo mkswap /swap-build > /dev/null && sudo swapon /swap-build
    df -h /; free -g
}
