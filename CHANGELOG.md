# Changelog

## Unreleased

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
