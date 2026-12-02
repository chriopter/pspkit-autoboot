#!/usr/bin/env bash
# Linux USB/IP receiver. Run as root on the build server.
set -euo pipefail
umask 077
state=/run/pspkit-autoboot
case ${1:-} in
    receive)
        [[ $# == 2 && $2 =~ ^[[:alnum:]]{10}$ ]] || exit 2
        usb=/root/.pspkit-$2-usb
        cycle=/root/.pspkit-$2-cycle
        # The private network namespace contains the TCP adapter usbip needs.
        exec unshare --net --pid --fork --kill-child "$0" listen "$usb" "$cycle"
        ;;
    listen)
        usb=$2 cycle=$3
        install -d -m 700 "$state"
        exec 9>"$state/receiver.lock"
        flock -w 8 9 || { echo 'A PSP receiver is already active.' >&2; exit 1; }
        trap 'rm -f -- "$state/cycle" "$usb" "$cycle"' EXIT
        trap 'exit' TERM HUP INT
        ln -sfn "$cycle" "$state/cycle"
        modprobe vhci-hcd
        ip link set lo up
        socat TCP4-LISTEN:3240,bind=127.0.0.1,reuseaddr,fork "UNIX-CONNECT:$usb" 2>/dev/null &
        proxy=$!
        while kill -0 "$proxy" 2>/dev/null; do
            if ! lsusb -d 054c:01c9 >/dev/null; then
                bus=$(usbip list -r 127.0.0.1 2>/dev/null |
                    awk '/\(054c:01c9\)/ {sub(/:$/, "", $1); print $1; exit}') || bus=
                [[ -z $bus ]] || usbip attach -r 127.0.0.1 -b "$bus" || true
            fi
            # OpenSSH closes stdin when the workstation disconnects.
            if read -rt 2; then continue; elif (( $? <= 128 )); then exit; fi
        done
        exit 1
        ;;
    cycle)
        [[ -S $state/cycle ]] || { echo 'PSP tunnel is offline.' >&2; exit 1; }
        if command -v pspsh >/dev/null && timeout 4 pspsh -e ver 2>/dev/null | grep -q PSPLink; then
            timeout 10 pspsh -e poweroff >/dev/null 2>&1 || true
            sleep 2
        fi
        reply=$(socat -u "UNIX-CONNECT:$state/cycle" STDOUT)
        [[ $reply == OK ]] || { echo "Relay cycle failed: ${reply:-no reply}" >&2; exit 1; }
        echo 'Power restored. The receiver will reattach the PSP.'
        ;;
    *) echo "Usage: $0 cycle" >&2; exit 2 ;;
esac
