#!/usr/bin/env bash
# Installs or updates the plugin on the e-reader over ADB (Linux and macOS).
# USB debugging must be enabled on the e-reader.
set -euo pipefail

usage() {
    echo "Usage: ./install.sh [--restart] [--serial ID] [--data-dir DIR] [--adb PATH]"
}

restart=0
serial=""
data_dir=/sdcard/koreader
adb=adb
while [ $# -gt 0 ]; do
    case "$1" in
        --restart) restart=1 ;;
        --serial) serial="${2:?--serial needs a value}"; shift ;;
        --data-dir) data_dir="${2:?--data-dir needs a value}"; shift ;;
        --adb) adb="${2:?--adb needs a value}"; shift ;;
        -h|--help) usage; exit 0 ;;
        *) usage >&2; exit 2 ;;
    esac
    shift
done

package=org.koreader.launcher
target="$data_dir/plugins/onyxsync-lite.koplugin"
# Git Bash on Windows would otherwise rewrite device paths
export MSYS_NO_PATHCONV=1

fail() {
    echo "$1" >&2
    exit 1
}

run_adb() {
    if [ -n "$serial" ]; then "$adb" -s "$serial" "$@"; else "$adb" "$@"; fi
}

command -v "$adb" >/dev/null 2>&1 || fail "adb not found: install the Android platform-tools."
state=$(run_adb get-state 2>/dev/null | tr -d '\r') || true
[ "$state" = device ] || fail "No usable device. Enable USB debugging on the e-reader, plug it in and accept the prompt on its screen. With several devices, use --serial (see 'adb devices')."

cd "$(dirname "$0")"
echo "Device: $(run_adb shell getprop ro.product.model | tr -d '\r')"
run_adb shell "mkdir -p '$target'"
for file in *.lua; do
    run_adb push "$file" "$target/$file" >/dev/null
done
echo "Plugin copied: $target"

# BOOX freezes apps by disabling them: they can then only be opened on the device
frozen=$(run_adb shell pm list packages -d "$package")
if [ "$restart" = 1 ] && [[ $frozen != *"$package"* ]]; then
    run_adb shell am force-stop "$package"
    # 'am start' exits with 0 even when it fails
    output=$(run_adb shell "am start -n $package/.MainActivity 2>&1")
    [[ $output != *Error* ]] || fail "KOReader could not be restarted: open it on the e-reader."
    echo "KOReader restarted."
else
    echo "Quit and reopen KOReader on the e-reader to load the plugin."
fi
