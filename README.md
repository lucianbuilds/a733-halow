# Wi-Fi HaLow (MM6108) for the Orange Pi 4 Pro (Allwinner A733)

This is a prebuilt, tested bundle that gets the **Heltec HT-HC01P V2** Raspberry Pi HAT (Morse Micro MM6108, 802.11ah over SPI) running on an **Orange Pi 4 Pro** with Armbian.

| | |
|---|---|
| Board | Orange Pi 4 Pro, Allwinner A733 (`sun60iw2`) |
| OS | Armbian, Debian Trixie, kernel **`6.6.98-vendor-sun60iw2`** |
| Radio | Heltec HT-HC01P V2.0 HAT (MM6108, SPI) |
| Driver | Morse Micro `morse_driver` `rel_mm6108_2_3_0_2026_Nov_08` |
| Firmware | Morse Micro `mm6108.bin` from release mm6108-2.3.0 |

> `morse.ko` only loads on kernel `6.6.98-vendor-sun60iw2`. The installer checks this and stops if your kernel doesn't match.

## Contents

```
modules/morse.ko                        Morse Micro driver, SPI build (debug symbols stripped)
overlay/sun60i-a733-morse-spi.dtbo      Compiled device tree overlay
dts/sun60i-a733-morse-spi.dts           Source of the overlay
firmware/mm6108.bin                     Morse Micro MM6108 firmware (unmodified)
firmware/bcf_HC01P-V2.bin               Board config file (Morse Micro bcf_mf08651_us.bin, unmodified)
firmware/LICENSE.morse-firmware         Morse Micro binary licence covering the two files above
bin/                                    morse_cli, hostapd_s1g, hostapd_cli_s1g, wpa_supplicant_s1g, wpa_cli_s1g
etc/modprobe.d/morse.conf               enable_ext_xtal_init=1
etc/NetworkManager/conf.d/              Keeps NetworkManager off wlan1
configs/                                Example AP and station configs
etc/systemd/system/halow.service        Optional service that starts HaLow at boot
etc/default/halow                       Settings for that service
sbin/halow-up                           Script the service runs
scripts/                                install.sh, verify.sh, uninstall.sh
SHA256SUMS                              Checksums of every binary
```

## Install

```bash
git clone https://github.com/lucianbuilds/a733-halow.git
cd a733-halow
sha256sum -c SHA256SUMS
sudo ./scripts/install.sh
sudo poweroff
```

1. **Fit the antenna before you power on.** Transmitting with nothing on the SMA connector can damage the RF front end.
2. Seat the HAT on the 40-pin header and boot.
3. Run `sudo ./scripts/verify.sh`. You should see:

```
Morse_cli Version: rel_mm6108_2_3_0_2026_Nov_08
FW Version: rel_mm6108_2_3_0_2026_Nov_08
```

To remove everything, run `sudo ./scripts/uninstall.sh`.

## Wiring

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

## What had to change for the A733

1. **SPI3, not SPI0.** Header pins 19, 21, 23 and 24 are `spi3` on this board.
2. **PE4 is SPI3_CS1 in the stock DTB.** The overlay removes PE4 from `spi3_pin_default` and `spi3_pin_sleep` and sets `sunxi,spi-num-cs = <1>`, which frees PE4 for BUSY.
3. **Binding.** The compatible string is `morsemicro,mm6108-spi`, WAKE and BUSY go together in `power-gpios`, and `mm6108@0` must **not** have `pinctrl-0`. If it does, sunxi pinctrl claims PD0 as an input and the driver can't reset the chip.
4. **External crystal.** The HT-HC01P needs `enable_ext_xtal_init=1`. Without it, CMD63 fails with `-70` (`-ECOMM`).
5. **No `CONFIG_CRC7` in the vendor kernel.** The driver carries its own `crc7_be()`.
6. **S1G userspace.** Debian's hostapd and wpa_supplicant don't support 802.11ah, so Morse Micro's `hostap` fork and `morse_cli` (built with `CONFIG_MORSE_TRANS_NL80211=1`) are included.

## Start at boot (optional)

The installer asks whether HaLow should start at boot, and in which mode:

- **Access point**: runs `hostapd_s1g` with `/etc/hostapd_s1g.conf` and gives `wlan1` the address `10.42.0.1/24`.
- **Station**: runs `wpa_supplicant_s1g` with `/etc/wpa_supplicant_s1g.conf` and gets an address by DHCP. You can set a static one instead.

To skip the question, for example in a script, set the answer up front: `sudo HALOW_AUTOSTART=ap ./scripts/install.sh` (accepts `ap`, `sta` or `none`).

Settings are in `/etc/default/halow`:

```bash
HALOW_MODE=ap            # ap or sta
HALOW_IF=wlan1
AP_ADDR=10.42.0.1/24     # AP mode
STA_ADDR=dhcp            # STA mode: dhcp or e.g. 10.42.0.2/24
STA_GATEWAY=             # STA mode, static address only
```

Change the SSID and password in the hostapd or wpa_supplicant config **before** you enable the service. To manage it later:

```bash
sudo systemctl enable --now halow    # turn on
sudo systemctl disable --now halow   # turn off
systemctl status halow               # check
journalctl -u halow -b               # logs
```

The service loads the driver, waits up to 30 seconds for `wlan1` to appear, and restarts itself if it fails. In AP mode it does not hand out addresses. If clients need DHCP, run `dnsmasq` on `wlan1` too.

## Running an AP or station by hand

Edit `ssid` and `sae_password` in `/etc/hostapd_s1g.conf` or `/etc/wpa_supplicant_s1g.conf` first.

```bash
# Access point: US channel 40, 4 MHz, 922 MHz, WPA3-SAE
sudo ip addr add 10.42.0.1/24 dev wlan1
sudo hostapd_s1g /etc/hostapd_s1g.conf

# Station
sudo wpa_supplicant_s1g -D nl80211 -i wlan1 -c /etc/wpa_supplicant_s1g.conf -B
sudo dhclient wlan1
```

Without a second HaLow radio, you can still confirm transmission with `sudo morse_cli stats`, or with an RTL-SDR tuned near 921 MHz while you send broadcast UDP on `wlan1`.

## Sources and licences

- Driver: [MorseMicro/morse_driver](https://github.com/MorseMicro/morse_driver) (Dual BSD/GPL)
- Firmware and BCF: [MorseMicro/morse-firmware](https://github.com/MorseMicro/morse-firmware), redistributed unmodified under the Morse Micro Binary Distribution Licence (`firmware/LICENSE.morse-firmware`), for use only with Morse Micro HaLow hardware
- Tools: [MorseMicro/morse_cli](https://github.com/MorseMicro/morse_cli), [MorseMicro/hostap](https://github.com/MorseMicro/hostap) (BSD)
- The overlay, scripts and docs in this repo are GPL-2.0 (`LICENSE`).
