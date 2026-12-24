# Changelog

## v1.0.3 (2026-12-24)

- **Added:** support for Orange Pi's own Linux 6.18 image. `install.sh` uses the kernel headers the image ships in `/opt`, rebuilds the two header tools that are compiled for a PC, and adds a `halow` boot entry with its own device tree because the image can't load overlays. The original boot entry is unchanged.
- **Fixed:** `verify.sh` reported "no firmware version" when the HaLow interface was down, for example when HaLow does not start at boot. It now brings the interface up for the check.

## v1.0.2 (2026-12-23)

- **Fixed:** the HaLow interface is now always called `halow0`. It used to take whichever `wlanN` was free at boot, so it could swap names with the onboard Wi-Fi, and `halow.service` then failed on the wrong radio. A new `/etc/systemd/network/10-halow.link` matches the driver and sets the name. When you upgrade, the installer changes `wlanN` to `halow0` in `/etc/hostapd_s1g.conf` and `/etc/default/halow`. Update any scripts of your own that use `wlan1`.
- **Fixed:** NetworkManager is now told to ignore `halow0` instead of `wlan1`, which could be the onboard Wi-Fi.
- **Fixed:** `verify.sh` passed when `wlan1` was the onboard Wi-Fi. It now checks the driver behind the interface, that the firmware answers, and that `halow.service` is running if it is enabled.
- **Added:** `install.sh` asks which hardware is fitted. **Heltec HAT** (default) installs the prebuilt overlay with the HAT's SPI3 pins. **Custom pinout** asks for the SPI controller and each pin (SCLK, MOSI, MISO, CS0, RESET, WAKE, BUSY, IRQ), the SPI clock, the external crystal setting and an optional BCF file, then generates and compiles the overlay on the board. Answers are saved to `/etc/halow-pinout.conf` and offered as defaults next time. `HALOW_PINOUT` and the `HALOW_PIN_*` variables answer without prompts.

## v1.0.1 (2026-12-20)

- **Fixed:** `morse.ko` now uses a correct `crc7_be()` fallback (`table[crc ^ byte]`, as in the kernel's `lib/crc7.c`). The v1.0.0 module used the pre-3.16 algorithm (`table[(crc << 1) ^ byte]`) with the current table, which gives wrong CRCs on SPI commands and can read past the end of the table.
- **Changed:** `morse.ko` is no longer shipped prebuilt. `install.sh` builds it on the board with DKMS from Morse Micro's `morse_driver` tag `mm6108-2.3.0` plus `patches/`, and DKMS rebuilds it after kernel updates. The release tarball bundles the driver source in `src/`, so no GitHub access is needed.
- **Changed:** the installer no longer refuses kernels other than `6.6.98-vendor-sun60iw2`; it warns and lets DKMS try.
- **Added:** `HALOW_COUNTRY` sets the driver's regulatory country in `/etc/modprobe.d/morse.conf`.
- **Added:** `verify.sh` checks the DKMS build for the running kernel.
- **Fixed:** `verify.sh` reported the overlay as missing even when it was applied (`/proc/device-tree` is a symlink).
- **Docs:** the README now covers how the pieces fit together, regulatory region setup, known limitations, troubleshooting and building by hand.

## v1.0.0 (2026-12-15)

- First release: prebuilt `morse.ko` for `6.6.98-vendor-sun60iw2`, spi3 overlay, firmware, S1G tools, install/verify/uninstall scripts and optional `halow.service`.
