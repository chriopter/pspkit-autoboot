#!/usr/bin/env bash
# Run on the Linux workstation connected to the PSP.
set -euo pipefail
cd "$(dirname "$(realpath "$0")")"

# socat invokes this fixed action. No input from the peer is interpreted.
if [[ ${1:-} == --cycle ]]; then
    exec 9>"$2/cycle.lock"
    flock -n 9 || { echo BUSY; exit 1; }
    # shellcheck source=/dev/null
    source "${PSPKIT_ENV:-$HOME/.config/pspkit-autoboot.env}"
    case "$RELAY" in shelly|homeassistant|esphome) ;; *) exit 1 ;; esac
    # shellcheck source=/dev/null
    source "relay/$RELAY.sh"
    trap 'relay on' EXIT
    relay off
    sleep "${OFF_S:-15}"
    relay on
    trap - EXIT
    echo OK
    exit
fi

if [[ $# != 1 || $1 == -* ]]; then
    echo "Usage: $0 root@server" >&2
    exit 2
fi
helper_dir=${PSPKIT_USB_HELPERS:-$HOME/.local/lib/pspkit-autoboot}
for helper in usbip_libusb usbipd_libusb; do
    [[ -x $helper_dir/$helper ]] || { echo "Run remote/install-usb-exporter.sh first." >&2; exit 1; }
done
for cmd in bwrap socat ssh flock; do command -v "$cmd" >/dev/null; done
umask 077
work=$(mktemp -d /tmp/pspkit.XXXXXXXXXX)
token=${work##*.}
mkdir "$work/export"
mkfifo "$work/live"
exec 8<>"$work/live"
pids=()
cleanup() {
    for pid in "${pids[@]}"; do kill "$pid" 2>/dev/null || true; done
    wait || true
    rm -rf -- "$work"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
# bwrap confines the exporter to loopback and a single USB device node.
# Recreate it when the PSP gets a new device number after a relay cycle.
watch_usb() {
    child=
    trap '[[ -z $child ]] || kill "$child" 2>/dev/null || true' EXIT
    trap 'exit' TERM INT
    while :; do
        for dev in /sys/bus/usb/devices/*; do
            [[ -f $dev/idVendor && $(<"$dev/idVendor") == 054c &&
               $(<"$dev/idProduct") == 01c9 ]] || continue
            number=$(<"$dev/devnum")
            printf -v node '/dev/bus/usb/%03d/%03d' "$(<"$dev/busnum")" "$number"
            [[ -r $node && -w $node ]] || continue
            # The sandbox shell receives the selected bus ID as its first argument.
            # shellcheck disable=SC2016
            bwrap --die-with-parent --unshare-pid --unshare-net --unshare-ipc --new-session --clearenv \
                --setenv PATH /usr/bin:/bin --ro-bind /usr /usr \
                --ro-bind /bin /bin --ro-bind /lib /lib --ro-bind-try /lib64 /lib64 \
                --ro-bind /sys /sys --proc /proc --dev /dev --dev-bind "$node" "$node" \
                --tmpfs /tmp --ro-bind "$helper_dir" /helpers --bind "$work/export" /run/pspkit \
                /bin/bash -ec '/helpers/usbip_libusb bind -b "$1"
                    /helpers/usbipd_libusb -4 &
                    socat UNIX-LISTEN:/run/pspkit/usb,unlink-early,fork TCP4:127.0.0.1:3240 &
                    wait -n; exit 1' bash "$(<"$dev/busnum")-$number" &
            child=$!
            while [[ -e $node && -f $dev/devnum && $(<"$dev/devnum") == "$number" ]]; do
                kill -0 "$child" 2>/dev/null || { wait "$child"; exit 1; }
                sleep 1
            done
            kill "$child" 2>/dev/null || true
            wait "$child" || true
            child=
            break
        done
        sleep 1
    done
}
watch_usb &
pids+=("$!")
# Use a fixed executable path even when the checkout name contains spaces.
ln -s "$PWD/share-psp.sh" "$work/control"
socat -t 120 "UNIX-LISTEN:$work/cycle,fork" "EXEC:$work/control --cycle $work" &
pids+=("$!")
ssh -F none -a -x -T -o ExitOnForwardFailure=yes -o ServerAliveInterval=15 \
    -o ServerAliveCountMax=3 -R "/root/.pspkit-$token-usb:$work/export/usb" \
    -R "/root/.pspkit-$token-cycle:$work/cycle" -- "$1" \
    "exec /usr/local/bin/remote-psp.sh receive $token" <&8 &
pids+=("$!")
wait -n "${pids[@]}"
