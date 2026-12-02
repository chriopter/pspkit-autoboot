# pspkit-autoboot
**Autoboot can automatically turn on and off a PSP and start [PSPDevs PSPLink](https://github.com/pspdev/psplinkusb) for a fully closed dev loop, even on hard freezes.**

Unattended PSP-1000 test bench:

- **One relay switches the PSP and the ESP32** together (e.g. a smart plug).
- **Boots straight into PSPLink** on power-on, no button press.
- **`autoboot.sh` power-cycles back into PSPLink**, e.g. to recover from and debug system freezes.

An ESP32-C3 inside an empty battery shell poses as the battery, "inserts" itself after power-on and passes Syscon's battery authentication with serial `0x00000000` (autoboot). ARK then starts PSPLink instead of the XMB. The PSP itself stays unmodified: no soldering, no opening the case.

<p>
  <img src="assets/battery.svg" alt="Wiring inside the battery shell" height="360">
  <img src="assets/photo.jpg" alt="PSP-1000 with the ESP32 in its battery shell" height="360">
</p>

> The two diodes that drop 5 V to ≈ 3.7 V on `+` are a hack; a proper 3.7 V regulator would be better. Never put 5 V on `+` directly.

## How to use

**1. ESP32:** flash the sketch.

```
arduino-cli compile --fqbn esp32:esp32:esp32c3:CDCOnBoot=cdc .
arduino-cli upload -p /dev/ttyACM0 --fqbn esp32:esp32:esp32c3:CDCOnBoot=cdc .
```

**2. PSP:** needs ARK with cIPL, nothing is written to NAND. In `PSP/SAVEDATA/ARK_01234/`:

- Back up `VBOOT.PBP` and `SETTINGS.TXT`
- Copy PSPLink's `EBOOT.PBP` as `VBOOT.PBP`, plus its `.prx` files and `psplink.ini`
- In `SETTINGS.TXT`:
  ```
  always, launcher, on
  always, skiplogos, on
  ```

**XMB instead of PSPLink, once:** hold SELECT while the PSP powers on. ARK then skips `SETTINGS.TXT` for that start, the launcher with it, and the normal XMB comes up; the next start without the button is PSPLink again. (START held skips the plugins instead.)

**3. autoboot.sh:** the relay is a module in `relay/` (Shelly plug, Home Assistant, ESPHome), picked in `~/.config/pspkit-autoboot.env`, e.g. `RELAY=shelly` and `SHELLY_URL=http://…`.

```
./autoboot.sh                    # power-cycle, wait for PSPLink
test/cycletest.sh <runs> <dir>   # repeat it
```

## Remote PSPLink

The Linux workstation opens an outbound SSH tunnel to a Linux build server and shares the PSPLink USB device and a fixed relay power-cycle command through private sockets. The server automatically reattaches the PSP after a reboot, and `host0:` uses the build directory served by `usbhostfs_pc` on the server. Sharing stays off after setup and after each workstation reboot until you start a session manually.

```bash
# Workstation setup (requires bubblewrap, socat, git, autotools, libtool, make, C compiler, libusb headers)
./remote/install-usb-exporter.sh
scp remote-psp.sh root@SERVER:/usr/local/bin/   # server needs socat, usbip, usbutils, iproute2 and PSPLink

# Start sharing when needed. Press Ctrl+C to stop.
./share-psp.sh root@SERVER

# Optional background session (SSH key required for unattended reconnects)
systemd-run --user --collect --unit=pspkit-share -p Restart=always -p RestartSec=5 "$PWD/share-psp.sh" root@SERVER

# On the build server
usbhostfs_pc -n /path/to/builds                # once, if no hostfs service is running
pspsh -e ver
remote-psp.sh cycle                            # recover even after a hard freeze

# Stop the optional background session on the workstation
systemctl --user stop pspkit-share
```

Based on [Baryon ESPer](https://github.com/NyxefTheRealOne/Baryon_ESPer) and [BaryonSweeper](https://github.com/khubik2/pysweeper). GPL-3.0.
