# Wi-Fi HaLow (Morse Micro MM6108) on the Orange Pi 4 Pro (Allwinner A733)

This repo gets the **Heltec HT-HC01P V2** Raspberry Pi HAT working on an **Orange Pi 4 Pro** running Armbian. The HAT carries a Morse Micro MM6108 802.11ah radio and talks to the board over SPI.

| | |
|---|---|
| Board | Orange Pi 4 Pro, Allwinner A733 (`sun60iw2`) |
| OS | Armbian Debian Trixie, vendor kernel `6.6.98-vendor-sun60iw2` |
| Radio | Heltec HT-HC01P V2.0 (MM6108-MF08651 module, SPI) |
| Morse release | `mm6108-2.3.0` (driver, firmware, `morse_cli`, `hostap`) |

## What's in here

| Path | Purpose |
|---|---|
| `patches/` | A patch for Morse's `morse_driver` that adds a `crc7_be()` fallback, needed because the Armbian vendor kernel is built without `CONFIG_CRC7` |
| `dts/sun60i-a733-morse-spi.dts` | Device tree overlay that binds the MM6108 to `spi3` on the 40-pin header |
| `scripts/install.sh` | Builds and installs everything from source on the board |
| `scripts/install-prebuilt.sh` | Installs a release tarball (only works on the exact kernel it was built for) |
| `scripts/verify.sh` | Checks the overlay, the module, the interface and the firmware version |
| `configs/` | Example `hostapd_s1g` (AP) and `wpa_supplicant_s1g` (station) configs |
| `.github/workflows/build.yml` | CI that builds `morse.ko` and the S1G tools against the Armbian vendor headers and publishes a release tarball |

Morse Micro's firmware and BCF blobs are **not** stored in this repo. The installer pulls them from [MorseMicro/morse-firmware](https://github.com/MorseMicro/morse-firmware) at the pinned tag. Release tarballs include them unmodified, along with Morse's binary licence, as that licence allows.

## Quick start (build on the board)

```bash
sudo apt install -y git
git clone https://github.com/lucianbuilds/a733-halow.git
cd a733-halow
sudo ./scripts/install.sh        # roughly 15 to 25 minutes on the board
sudo poweroff
```

Then **fit the antenna before you power up**, because running the RF front end without a load can damage it. Seat the HAT on the 40-pin header, boot, and run:

```bash
sudo ./scripts/verify.sh
```

`morse_cli -i wlan1 version` should report `rel_mm6108_2_3_0_...` for both the CLI and the firmware.

The installer reads these environment overrides: `COUNTRY` (default `US`), `BCF` (default `bcf_mf08651_us.bin`; use `bcf_mf08651_jp.bin` for Japan), `HALOW_IF` (default `wlan1`) and `MORSE_TAG`. You can run a single stage with `sudo ./scripts/install.sh driver` (stages: `deps firmware driver overlay tools config`).

## Quick start (prebuilt release)

If your board runs the same kernel release as a [release](../../releases), download it, then:

```bash
tar xzf a733-halow-*.tar.gz && cd a733-halow-*/
sudo ./install-prebuilt.sh
```

The script refuses to install if `uname -r` doesn't match the kernel the module was built for.

## Wiring (HAT to Orange Pi 4 Pro)

| HAT signal | Header pin | A733 pin | Device tree |
|---|---|---|---|
| MOSI | 19 | PE2 | `spi3` |
| MISO | 21 | PE3 | `spi3` |
| SCLK | 23 | PE1 | `spi3` |
| CS0 | 24 | PE12 | `spi3` CS0 |
| WAKE | 5 | PB3 | `power-gpios[0] = <&pio 1 3 0>` |
| BUSY | 26 | PE4 | `power-gpios[1] = <&pio 4 4 0>` |
| IRQ | 22 | PD23 | `spi-irq-gpios = <&pio 3 23 0>` |
| RESET | 29 | PD0 | `reset-gpios = <&pio 3 0 0>` |

Allwinner bank numbers: PA=0, PB=1, PC=2, PD=3, PE=4.

## Why each fix is needed

1. **Header package name.** Armbian calls it `linux-headers-vendor-sun60iw2`, not `linux-headers-$(uname -r)`.
2. **SPI3, not SPI0.** Header pins 19, 21, 23 and 24 are `spi3` on this board.
3. **PE4 belongs to SPI3_CS1 in the stock DTB.** The overlay drops PE4 from `spi3_pin_default`/`spi3_pin_sleep` and sets `sunxi,spi-num-cs = <1>` so the driver can use PE4 as BUSY.
4. **DT binding details.** The compatible string is `morsemicro,mm6108-spi`, WAKE and BUSY go together in `power-gpios`, and the `mm6108@0` node must **not** have a `pinctrl-0`, or sunxi pinctrl claims PD0 as an input and the driver can't reset the chip.
5. **External crystal.** The HT-HC01P needs `enable_ext_xtal_init=1`, otherwise CMD63 fails with `-70` (`-ECOMM`). The installer sets it in `/etc/modprobe.d/morse.conf`.
6. **No `CONFIG_CRC7`.** The vendor kernel doesn't export `crc7_be`, so the patch adds a copy of `lib/crc7.c`. Morse's `-Werror` is also dropped, because the vendor toolchain raises warnings that Morse doesn't see.
7. **Stock hostapd/wpa_supplicant can't do S1G.** Morse's `hostap` fork and `morse_cli` (with `CONFIG_MORSE_TRANS_NL80211=1`) are built instead.

## Running an access point or a station

Edit `ssid` and `sae_password` in `/etc/hostapd_s1g.conf` (or `/etc/wpa_supplicant_s1g.conf`) first.

```bash
# Access point: US channel 40, 4 MHz, op class 70, WPA3-SAE
sudo ip addr add 10.42.0.1/24 dev wlan1
sudo hostapd_s1g /etc/hostapd_s1g.conf

# Station
sudo wpa_supplicant_s1g -D nl80211 -i wlan1 -c /etc/wpa_supplicant_s1g.conf -B
sudo dhclient wlan1
```

Without a second HaLow radio you can still confirm transmission with `sudo morse_cli stats`, or watch an RTL-SDR tuned near 921 MHz while you send broadcast UDP on `wlan1`.

## Uninstall

```bash
sudo ./scripts/uninstall.sh
```

## Licences

The patch, overlay and scripts in this repo are GPL-2.0, the same licence as `morse_driver`. Morse Micro's firmware and BCF files are covered by Morse Micro's Binary Distribution Licence, which is shipped next to them in every release.
