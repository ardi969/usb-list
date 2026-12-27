#!/usr/bin/env bash
# Smoke tests for usb-list, against a fixture sysfs tree.
# shellcheck disable=SC2319  # ok() deliberately receives $? of a condition
set -u

cd "$(dirname "$0")/.." || exit 1
BIN="$PWD/usb-list"
PASS=0
FAIL=0

ok() {
    # ok DESCRIPTION CONDITION-EXIT-CODE
    if [ "$2" -eq 0 ]; then
        PASS=$((PASS + 1))
    else
        FAIL=$((FAIL + 1))
        printf 'FAIL: %s\n' "$1"
    fi
}

contains() { case "$1" in *"$2"*) return 0 ;; *) return 1 ;; esac; }
not_contains() { case "$1" in *"$2"*) return 1 ;; *) return 0 ;; esac; }

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
SYS="$TMP/sysfs"
mkdir -p "$SYS"

# make_device NAME VID PID CLASS SPEED BUS DEV MANUFACTURER PRODUCT [SERIAL]
make_device() {
    local dir="$SYS/$1"
    mkdir -p "$dir"
    printf '%s\n' "$2" > "$dir/idVendor"
    printf '%s\n' "$3" > "$dir/idProduct"
    printf '%s\n' "$4" > "$dir/bDeviceClass"
    [ -n "$5" ] && printf '%s\n' "$5" > "$dir/speed"
    printf '%s\n' "$6" > "$dir/busnum"
    printf '%s\n' "$7" > "$dir/devnum"
    [ -n "$8" ] && printf '%s\n' "$8" > "$dir/manufacturer"
    [ -n "$9" ] && printf '%s\n' "$9" > "$dir/product"
    [ -n "${10:-}" ] && printf '%s\n' "${10}" > "$dir/serial"
    printf '1\n' > "$dir/authorized"
    printf 'unknown\n' > "$dir/removable"
    printf '0\n' > "$dir/maxchild"
}

add_driver() {
    # add_driver DEVICE INTERFACE DRIVER
    mkdir -p "$SYS/$1/$2"
    ln -s "../../drivers/$3" "$SYS/$1/$2/driver"
}

# Root hub.
make_device usb1 1d6b 0002 09 480 1 1 "Linux 6.8.0 xhci-hcd" "xHCI Host Controller"
printf '2.00\n' > "$SYS/usb1/version"
printf '4\n' > "$SYS/usb1/maxchild"
add_driver usb1 "usb1:1.0" hub

# External hub.
make_device 1-1 05e3 0610 09 480 1 2 "Genesys Logic" "USB2.0 Hub"
printf '2.00\n' > "$SYS/usb1/version"
printf '2.00\n' > "$SYS/1-1/version"
printf '4\n' > "$SYS/1-1/maxchild"
printf 'fixed\n' > "$SYS/1-1/removable"
add_driver 1-1 "1-1:1.0" hub

# Flash drive behind the hub, two interfaces, serial present.
make_device 1-1.2 0781 5581 08 5000 1 3 "SanDisk" "Ultra" "SECRET123"
printf '3.00\n' > "$SYS/1-1.2/version"
printf '1.00\n' > "$SYS/1-1.2/bcdDevice"
printf 'removable\n' > "$SYS/1-1.2/removable"
add_driver 1-1.2 "1-1.2:1.0" usb-storage
add_driver 1-1.2 "1-1.2:1.1" uas
add_driver 1-1.2 "1-1.2:1.2" usb-storage

# Keyboard, not authorized.
make_device 1-2 046d c31c 03 12 1 4 "Logitech" "Keyboard K120"
printf '0\n' > "$SYS/1-2/authorized"
add_driver 1-2 "1-2:1.0" usbhid

# Unnamed vendor device, no speed attribute, no driver.
make_device 1-3 ffff 0001 ff "" 1 5 "" ""

# A stray non-device entry must be ignored.
mkdir -p "$SYS/not-a-device"
printf 'junk\n' > "$SYS/not-a-device/readme"

out="$("$BIN" --sysfs "$SYS")"; rc=$?
ok "default run exits 0" "$rc"
contains "$out" "5 USB device(s)."; ok "counts 5 devices" $?
contains "$out" "SanDisk Ultra"; ok "flash drive listed" $?
contains "$out" "0781:5581"; ok "VID:PID shown" $?
contains "$out" "5G super"; ok "super speed label" $?
contains "$out" "480M high"; ok "high speed label" $?
contains "$out" "12M full"; ok "full speed label" $?
contains "$out" "mass-storage"; ok "class name" $?
contains "$out" "usb-storage,uas"; ok "drivers deduped and joined" $?
contains "$out" "[HUB]"; ok "hub flag" $?
contains "$out" "REMOVABLE"; ok "removable flag" $?
contains "$out" "UNAUTHORIZED"; ok "unauthorized flag" $?
contains "$out" "(unnamed device)"; ok "unnamed fallback" $?
not_contains "$out" "SECRET123"; ok "serial hidden by default" $?
not_contains "$out" "1-1.2:1.0"; ok "interfaces not listed as devices" $?

# Tree indent: flash drive (depth 2) indented more than the hub (depth 1).
hub_line="$(printf '%s\n' "$out" | grep 'USB2.0 Hub')"
flash_line="$(printf '%s\n' "$out" | grep 'SanDisk Ultra')"
case "$flash_line" in *"    SanDisk"*) rc=0 ;; *) rc=1 ;; esac
ok "depth-2 device indented 4 spaces" "$rc"
case "$hub_line" in *"  Genesys"*) rc=0 ;; *) rc=1 ;; esac
ok "depth-1 device indented 2 spaces" "$rc"

out="$("$BIN" --sysfs "$SYS" --serial --detail)"; rc=$?
ok "serial+detail exits 0" "$rc"
contains "$out" "serial SECRET123"; ok "serial shown with --serial" $?
contains "$out" "sysfs 1-1.2, USB 3.00, device v1.00, removable"; ok "detail line" $?
contains "$out" "4 ports"; ok "hub ports in detail" $?
contains "$out" "NOT authorized"; ok "unauthorized in detail" $?

out="$("$BIN" --sysfs "$SYS" --no-hubs)"; rc=$?
ok "no-hubs exits 0" "$rc"
contains "$out" "3 of 5 USB device(s) shown."; ok "no-hubs count" $?
not_contains "$out" "xHCI"; ok "root hub hidden" $?

out="$("$BIN" --sysfs "$SYS" --hubs-only)"
contains "$out" "2 of 5 USB device(s) shown."; ok "hubs-only count" $?

out="$("$BIN" --sysfs "$SYS" --match sandisk)"
contains "$out" "1 of 5 USB device(s) shown."; ok "match by name, case-insensitive" $?
out="$("$BIN" --sysfs "$SYS" --match usbhid)"
contains "$out" "Logitech"; ok "match by driver" $?
out="$("$BIN" --sysfs "$SYS" --match 046d)"
contains "$out" "Logitech"; ok "match by VID" $?

out="$("$BIN" --sysfs "$SYS" --min-speed 480)"
contains "$out" "3 of 5 USB device(s) shown."; ok "min-speed 480 keeps 3" $?
out="$("$BIN" --sysfs "$SYS" --min-speed 5000)"
contains "$out" "1 of 5 USB device(s) shown."; ok "min-speed 5000 keeps 1" $?

out="$("$BIN" --sysfs "$SYS" --sort speed --quiet)"
first="$(printf '%s\n' "$out" | head -1)"
contains "$first" "SanDisk"; ok "sort speed puts fastest first" $?
not_contains "$out" "BUS-DEV"; ok "quiet drops header" $?
not_contains "$out" "USB device(s)"; ok "quiet drops summary" $?

out="$("$BIN" --sysfs "$SYS" --sort name --quiet)"
first="$(printf '%s\n' "$out" | head -1)"
contains "$first" "(unnamed device)"; ok "sort name alphabetical" $?

out="$("$BIN" --sysfs "$SYS" --json)"; rc=$?
ok "json exits 0" "$rc"
printf '%s' "$out" | python3 -m json.tool > /dev/null; ok "json is valid" $?
contains "$out" '"speed_mbps": 5000'; ok "json numeric speed" $?
contains "$out" '"drivers": ["usb-storage", "uas"]'; ok "json drivers array" $?
contains "$out" '"depth": 2'; ok "json depth" $?
contains "$out" '"speed_mbps": null'; ok "json null speed" $?
not_contains "$out" "SECRET123"; ok "json hides serial by default" $?
out="$("$BIN" --sysfs "$SYS" --json --serial)"
contains "$out" '"serial": "SECRET123"'; ok "json serial with --serial" $?

out="$("$BIN" --sysfs "$SYS" --match nosuchthing 2>/dev/null)"; rc=$?
[ "$rc" -eq 1 ]; ok "no match exits 1" $?

mkdir -p "$TMP/empty"
out="$("$BIN" --sysfs "$TMP/empty" 2>/dev/null)"; rc=$?
[ "$rc" -eq 1 ]; ok "empty sysfs exits 1" $?
out="$("$BIN" --sysfs "$TMP/empty" --json)"; rc=$?
[ "$rc" -eq 1 ] && [ "$out" = "[]" ]; ok "empty json is [] with exit 1" $?

"$BIN" --sysfs "$TMP/does-not-exist" > /dev/null 2>&1; rc=$?
[ "$rc" -eq 2 ]; ok "missing sysfs exits 2" $?
"$BIN" --sysfs "$SYS" --no-hubs --hubs-only > /dev/null 2>&1; rc=$?
[ "$rc" -eq 2 ]; ok "conflicting hub flags exit 2" $?
"$BIN" --sysfs "$SYS" --sort bogus > /dev/null 2>&1; rc=$?
[ "$rc" -eq 2 ]; ok "bad sort exits 2" $?
"$BIN" --sysfs "$SYS" --min-speed fast > /dev/null 2>&1; rc=$?
[ "$rc" -eq 2 ]; ok "bad min-speed exits 2" $?
"$BIN" --bogus > /dev/null 2>&1; rc=$?
[ "$rc" -eq 2 ]; ok "unknown option exits 2" $?

out="$("$BIN" --sysfs "$SYS" --color)"
contains "$out" "$(printf '\033[32m')"; ok "colour on super speed" $?
contains "$out" "$(printf '\033[31m')"; ok "colour on unauthorized" $?
out="$(NO_COLOR=1 "$BIN" --sysfs "$SYS")"
not_contains "$out" "$(printf '\033[')"; ok "no colour when piped / NO_COLOR" $?

out="$("$BIN" --help)"; rc=$?
ok "help exits 0" "$rc"
contains "$out" "--min-speed"; ok "help documents options" $?
out="$("$BIN" --version)"
contains "$out" "usb-list 1.0.0"; ok "version" $?

# Real sysfs on this machine: must not crash either way.
"$BIN" > /dev/null 2>&1; rc=$?
[ "$rc" -eq 0 ] || [ "$rc" -eq 1 ]; ok "real sysfs run exits 0 or 1" $?

printf '%d passed, %d failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
