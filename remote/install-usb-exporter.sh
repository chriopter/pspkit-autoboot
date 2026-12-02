#!/usr/bin/env bash
# Build the libusb backend for the workstation. Requires git, autotools,
# libtool, make, a C compiler and libusb-1.0 development headers.
set -euo pipefail
build=$(mktemp -d)
trap 'rm -rf -- "$build"' EXIT
git clone -q https://github.com/novimusica/usbip-next.git "$build/src"
cd "$build/src"
git checkout -q d50d39138248b43a6f4a4e1efb9d9740cda38e8e
cd tools/usb/usbip/libusb
# Upstream stores every descriptor in slot zero. PSPLink uses multiple endpoints.
sed -i 's/fill_stub_endpoint(ep + num,/fill_stub_endpoint(ep + num++,/' stub/stub_dev.c
./autogen.sh
./configure --disable-shared --enable-static --with-dummy-driver
make -j4 CFLAGS='-O2 -Wno-error -fcommon' CPPFLAGS="-I$build/src/include/uapi"
install -d "$HOME/.local/lib/pspkit-autoboot"
install -m 755 src/{usbip_libusb,usbipd_libusb} "$HOME/.local/lib/pspkit-autoboot/"
