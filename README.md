# Wi-Fi HaLow (MM6108) for the Allwinner A733 Chip (Orange Pi 4 Pro)

This gets the **Heltec HT-HC01P V2** Raspberry Pi HAT (Morse Micro MM6108, 802.11ah over SPI) running on an **Orange Pi 4 Pro** with Armbian or Orange Pi's own image. The driver is built on the board with DKMS, so it follows kernel updates. Firmware, the device tree overlay and the S1G tools come prebuilt.

Support for other kernels and boards with the MM6108 chip is in development

| | |
|---|---|
| Board | Orange Pi 4 Pro, Allwinner A733 (`sun60iw2`) |
| OS | Armbian or Orange Pi's own image, both Debian Trixie (see [Tested images](#tested-images)) |
| Radio | Heltec HT-HC01P V2.0 HAT (MM6108, SPI) |
| Driver | Morse Micro `morse_driver` tag `mm6108-2.3.0` (`rel_mm6108_2_3_0_2026_Nov_08`), built with DKMS |
| Firmware | Morse Micro `mm6108.bin` from release mm6108-2.3.0 |

## Tested images

| Image | Kernel | Result |
|---|---|---|
| Armbian community 26.11.0-trunk.137, Debian Trixie | `6.6.98-vendor-sun60iw2` | Works |
| Orange Pi 4 Pro desktop, Debian Trixie | `6.18.67-sun60iw2-sun60iw2` | Works, see [Orange Pi's own image](#orange-pis-own-image) |

On both images, with the Heltec HAT: install, uninstall and reinstall, the DKMS build, `verify.sh`, and the access point starting by itself after a reboot. The custom pinout option was tested with the HAT's own pins only.

## How the pieces fit together

| Part | Made by | What it does |
|---|---|---|
| MM6108 chip and `mm6108.bin` | Morse Micro | The 802.11ah radio and the firmware the driver loads into it over SPI at boot |
| `morse.ko`, `hostap` fork, `morse_cli` | Morse Micro | Open-source Linux driver, S1G-capable `hostapd`/`wpa_supplicant`, and the diagnostics tool |
| HT-HC01P V2 module and HAT | Heltec | RF module, external crystal, SMA jack and the 40-pin adapter board |
| Board config file (`bcf_*.bin`) | Morse Micro | About 1.8 KB of RF calibration: TX power limits, front-end tuning and regional channel masks |

Because every MM6108 radio runs Morse Micro's silicon and firmware, the upstream driver and firmware work on the Heltec HAT.

## Contents

```
dkms/dkms.conf                          DKMS config for morse.ko
patches/                                Patches applied to morse_driver (crc7_be fallback, no -Werror)
src/morse_driver/                       Release tarball only: morse_driver at mm6108-2.3.0, so no GitHub access is needed
overlay/sun60i-a733-morse-spi.dtbo      Compiled device tree overlay
dts/sun60i-a733-morse-spi.dts           Source of the overlay
firmware/mm6108.bin                     Morse Micro MM6108 firmware (unmodified)
firmware/bcf_HC01P-V2.bin               Board config file (Morse Micro bcf_mf08651_us.bin, unmodified)
firmware/LICENSE.morse-firmware         Morse Micro binary licence covering the two files above
bin/                                    morse_cli, hostapd_s1g, hostapd_cli_s1g, wpa_supplicant_s1g, wpa_cli_s1g
etc/modprobe.d/morse.conf               enable_ext_xtal_init=1 (the installer adds country=)
etc/systemd/network/10-halow.link       Names the HaLow interface halow0
etc/NetworkManager/conf.d/              Keeps NetworkManager off halow0
configs/                                Example AP and station configs
etc/systemd/system/halow.service        Optional service that starts HaLow at boot
etc/default/halow                       Settings for that service
sbin/halow-up                           Script the service runs
scripts/                                install.sh, verify.sh, uninstall.sh, make-release.sh, extlinux.sh (boot entry helpers)
SHA256SUMS                              Checksums of every binary
```

## Install

Use the release tarball, or clone the repo (the installer then fetches `morse_driver` from GitHub).

```bash
tar xzf a733-halow-v1.0.3.tar.gz
cd a733-halow-v1.0.3
sha256sum -c SHA256SUMS
sudo ./scripts/install.sh
sudo poweroff
```

The installer installs `dkms`, a compiler and `linux-headers-vendor-sun60iw2`, then builds `morse.ko`. That takes a few minutes on the board. Outside the US, set your country first, for example `sudo HALOW_COUNTRY=JP ./scripts/install.sh` (see [Regulatory region](#regulatory-region)).

The installer first asks which hardware is fitted:

1. **Heltec HT-HC01P V2 HAT** (default). Uses the prebuilt overlay with the pins in [Wiring](#wiring).
2. **Custom pinout**, for a bare module or your own carrier board. See [Custom pinout](#custom-pinout).

1. **Fit the antenna before you power on.** Transmitting with nothing on the SMA connector can damage the RF front end.
2. Seat the HAT on the 40-pin header and boot.
3. Run `sudo ./scripts/verify.sh`. You should see:

```
Morse_cli Version: rel_mm6108_2_3_0_2026_Nov_08
FW Version: rel_mm6108_2_3_0_2026_Nov_08
```

To remove everything, run `sudo ./scripts/uninstall.sh`.

### Upgrading

Run the new `install.sh`, then reboot.

- **From v1.0.1 or older:** the HaLow interface is now always `halow0`. It used to take whichever `wlanN` was free at boot, so it could swap names with the onboard Wi-Fi. The installer changes `wlanN` to `halow0` in `/etc/hostapd_s1g.conf` and `/etc/default/halow` and keeps your other settings. Update any scripts of your own that use `wlan1`.
- **From v1.0.0:** the installer also removes the old prebuilt `/lib/modules/*/updates/morse.ko`, which had a broken `crc7_be()`, and replaces it with the DKMS build.

### Kernel updates

DKMS rebuilds `morse.ko` when a new kernel and its headers are installed. Armbian's `linux-headers-vendor-sun60iw2` package follows the kernel, so `sudo apt upgrade` is enough. Check after the reboot:

```bash
dkms status morse          # should say "installed" for the running kernel
sudo dkms autoinstall      # rebuild by hand if it does not
```

### Orange Pi's own image

On Orange Pi's Linux 6.18 image the installer does three things differently:

- **Kernel headers** come from the package the image ships in `/opt`. Two helper programs in it are built for a PC, so the installer rebuilds them on the board.
- **Boot entry.** This image boots through `/boot/extlinux/extlinux.conf` and can't load overlays. The installer merges the overlay into a copy of the board's device tree, `/boot/board-halow.dtb`, and adds a boot entry called `halow` that uses it. That entry becomes the default. The original entry is unchanged and can be picked in the boot menu.
- **Kernel updates.** After a kernel update, run the installer again, because the header tools and the boot entry belong to one kernel.

`uninstall.sh` removes the entry and makes the original one the default again.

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

## Custom pinout

Pick option 2 in the installer and it asks for each signal in turn. Type A733 pin names such as `PC1` or `PD23` (banks PA to PK), not header pin numbers. Press Enter to keep the value in brackets, which is the HAT pin the first time and your last answer after that.

| Question | Example | Goes into |
|---|---|---|
| SPI controller number | `3` | `spiN`, `spiN_pin_default`, `spiN_pin_sleep` |
| SCLK, MOSI, MISO, CS0 | `PE1`, `PE2`, `PE3`, `PE12` | `pins` of the SPI pin groups (only CS0 is used) |
| RESET | `PD0` | `reset-gpios` |
| WAKE, BUSY | `PB3`, `PE4` | `power-gpios` |
| IRQ | `PD23` | `spi-irq-gpios` |
| SPI clock in MHz | `20` | `spi-max-frequency` |
| External crystal (y/n) | `y` | `enable_ext_xtal_init` in `/etc/modprobe.d/morse.conf` |
| BCF file | empty | `/lib/firmware/morse/bcf_default.bin` (empty keeps the HC01P-V2 one) |

The SPI pins must be ones the chosen controller can mux to on the A733, and the installer checks that the running device tree has the `spiN` labels. It installs `device-tree-compiler`, writes the overlay source to `/boot/overlay-user/sun60i-a733-morse-spi.dts`, compiles it to the `.dtbo` next to it and saves your answers in `/etc/halow-pinout.conf`. Run the installer again to change them. Choosing the HAT later puts the prebuilt overlay back.

To answer without prompts, set the values up front. Anything left unset keeps its default:

```bash
sudo HALOW_PINOUT=custom HALOW_SPI_BUS=3 \
  HALOW_PIN_SCLK=PE1 HALOW_PIN_MOSI=PE2 HALOW_PIN_MISO=PE3 HALOW_PIN_CS=PE12 \
  HALOW_PIN_RESET=PD0 HALOW_PIN_WAKE=PB3 HALOW_PIN_BUSY=PE4 HALOW_PIN_IRQ=PD23 \
  HALOW_SPI_MHZ=20 HALOW_EXT_XTAL=y ./scripts/install.sh
```

`HALOW_PINOUT=hat` skips the question and uses the HAT.

## What had to change for the A733

1. **SPI3, not SPI0.** Header pins 19, 21, 23 and 24 are `spi3` on this board.
2. **PE4 is SPI3_CS1 in the stock DTB.** The overlay removes PE4 from `spi3_pin_default` and `spi3_pin_sleep` and sets `sunxi,spi-num-cs = <1>`, which frees PE4 for BUSY.
3. **Binding.** The compatible string is `morsemicro,mm6108-spi`, WAKE and BUSY go together in `power-gpios`, and `mm6108@0` must **not** have `pinctrl-0`. If it does, sunxi pinctrl claims PD0 as an input and the driver can't reset the chip.
4. **External crystal.** The HT-HC01P needs `enable_ext_xtal_init=1`. Without it, CMD63 fails with `-70` (`-ECOMM`).
5. **No `CONFIG_CRC7` in the vendor kernel.** The driver gets its own `crc7_be()` from `patches/0001-*.patch`. It uses the same table and algorithm as the kernel's `lib/crc7.c` (`table[crc ^ byte]`).
6. **`-Werror`.** The vendor kernel's gcc raises warnings Morse Micro never saw, so `patches/0002-*.patch` drops `-Werror`.
7. **S1G userspace.** Debian's hostapd and wpa_supplicant don't support 802.11ah, so Morse Micro's `hostap` fork and `morse_cli` (built with `CONFIG_MORSE_TRANS_NL80211=1`) are included.

## Start at boot (optional)

The installer asks whether HaLow should start at boot, and in which mode:

- **Access point**: runs `hostapd_s1g` with `/etc/hostapd_s1g.conf` and gives `halow0` the address `10.42.0.1/24`.
- **Station**: runs `wpa_supplicant_s1g` with `/etc/wpa_supplicant_s1g.conf` and gets an address by DHCP. You can set a static one instead.

To skip the question, for example in a script, set the answer up front: `sudo HALOW_AUTOSTART=ap ./scripts/install.sh` (accepts `ap`, `sta` or `none`).

Settings are in `/etc/default/halow`:

```bash
HALOW_MODE=ap            # ap or sta
HALOW_IF=halow0
AP_ADDR=10.42.0.1/24     # AP mode
AP_DHCP_RANGE=           # AP mode: e.g. 10.42.0.50,10.42.0.150, empty for no DHCP
STA_ADDR=dhcp            # STA mode: dhcp or e.g. 10.42.0.2/24
STA_GATEWAY=             # STA mode, static address only
```

A new access point gets a random password: see `sae_password` in `/etc/hostapd_s1g.conf`, and put the same one in `/etc/wpa_supplicant_s1g.conf` on the station. Set the SSID and password **before** you enable the service. To manage it later:

```bash
sudo systemctl enable --now halow    # turn on
sudo systemctl disable --now halow   # turn off
systemctl status halow               # check
journalctl -u halow -b               # logs
```

The service loads the driver, waits up to 30 seconds for `halow0` to appear, and restarts itself if it fails. 

In AP mode the installer also asks whether to hand out addresses to clients (or set `HALOW_DHCP=y` or `n`). That installs `dnsmasq-base` and sets `AP_DHCP_RANGE`. Clients get an address only, with no gateway or DNS server, because the installer does not set the board up as a router. In station mode with `STA_ADDR=dhcp` the installer adds `dhcpcd-base`.

To see the access point's state and connected stations:

```bash
sudo hostapd_cli_s1g -i halow0 status
sudo hostapd_cli_s1g -i halow0 all_sta
```

## Running an AP or station by hand

Edit `ssid` and `sae_password` in `/etc/hostapd_s1g.conf` or `/etc/wpa_supplicant_s1g.conf` first.

```bash
# Access point: US channel 40, 4 MHz, 922 MHz, WPA3-SAE
sudo ip addr add 10.42.0.1/24 dev halow0
sudo hostapd_s1g /etc/hostapd_s1g.conf

# Station
sudo wpa_supplicant_s1g -D nl80211 -i halow0 -c /etc/wpa_supplicant_s1g.conf -B
sudo dhcpcd halow0        # from the dhcpcd-base package
```

Without a second HaLow radio, see the end of [Troubleshooting](#troubleshooting) for ways to confirm transmission.

## Regulatory region

HaLow runs in sub-GHz bands that differ by country, so three things have to agree:

1. **The driver's country**: `country=` in `/etc/modprobe.d/morse.conf` (the installer writes `HALOW_COUNTRY`; without it, it keeps the country already set, or uses `US`). Change it and reload with `sudo modprobe -r morse && sudo modprobe morse`.
2. **The hostapd or wpa_supplicant country**: `country_code=` in `/etc/hostapd_s1g.conf` and `country=` in `/etc/wpa_supplicant_s1g.conf`. Pick a channel that is legal there.
3. **The board config file**: the BCF holds the channel masks and TX power limits. The included `bcf_HC01P-V2.bin` is Morse Micro's `bcf_mf08651_us.bin`, for the US 902–928 MHz band. Morse Micro also publishes `bcf_mf08651_jp.bin` in [morse-firmware](https://github.com/MorseMicro/morse-firmware/tree/main/bcf/morsemicro). For another BCF, copy it to `/lib/firmware/morse/` and point the `bcf_default.bin` link at it. The installer keeps that link when you run it again.

The HT-HC01P V2 is a 902–928 MHz module. For Europe (863–868 MHz) and other regions you need a module made for that band; the BCF alone does not change the RF front end. You are responsible for operating within your local rules.

The example configs use US channel 40 (4 MHz wide, centred on 922 MHz, `op_class=70`).

## Known limitations

- **Tested on two images only**, listed under [Tested images](#tested-images). DKMS will try other kernels, but nothing else has been tested.
- **Prebuilt userspace tools** (`bin/`) are built for Debian Trixie arm64. On other releases, build them from Morse Micro's `morse_cli` and `hostap` repos.
- **Not tested with a second HaLow radio yet**, so association, throughput and range have not been measured. Transmission was confirmed on 920–924 MHz.
- **US BCF only** in the bundle (see above).
- The board is not set up as a router, so HaLow clients do not get internet access through it.

## Troubleshooting

| Symptom | Likely cause and fix |
|---|---|
| `install.sh` stops with "no kernel headers" | Headers don't match the running kernel. Run `sudo apt upgrade`, reboot, and run the installer again. |
| DKMS build fails | Read `/var/lib/dkms/morse/2.3.0/build/make.log`. |
| `verify.sh`: no DKMS build for the running kernel | A kernel update happened without headers. Install `linux-headers-vendor-sun60iw2`, then `sudo dkms autoinstall`. |
| `mm6108@0 not in the live device tree` | The overlay wasn't applied. Check `user_overlays=sun60i-a733-morse-spi` in `/boot/armbianEnv.txt` and that `/boot/overlay-user/sun60i-a733-morse-spi.dtbo` exists, then reboot. |
| `dmesg` shows CMD63 failing with `-70` | `enable_ext_xtal_init=1` is missing from `/etc/modprobe.d/morse.conf`. |
| The driver can't reset the chip, or PD0 is stuck as an input | Something added `pinctrl-0` to `mm6108@0`. Use the overlay from this repo unchanged. |
| The driver fails to claim PE4 (BUSY) | PE4 is still `SPI3_CS1`. Make sure no other overlay re-enables `spi3` with two chip selects. |
| `halow0` doesn't appear | `dmesg | grep -i morse`. Look for firmware or BCF load errors, and check `/lib/firmware/morse/` holds `mm6108.bin` and `bcf_default.bin`. |
| The HaLow radio is still called `wlan0` or `wlan1` | Check `/etc/systemd/network/10-halow.link` exists, then reboot. |
| NetworkManager takes over `halow0` | Check `/etc/NetworkManager/conf.d/99-unmanaged-halow.conf`, then `sudo systemctl reload NetworkManager`. |
| A station finds the access point but never joins | The access point config needs `ieee80211w=2` next to `wpa_key_mgmt=SAE`. Installs from v1.0.3 or older lack it; run the new installer. |
| `hostapd_s1g` rejects the channel | The channel isn't allowed for the country set in the config, or the driver's `country=` differs from it. |
| `halow.service` keeps restarting | `journalctl -u halow -b`. |

To check transmission without a second radio, watch `sudo morse_cli -i halow0 stats`, or tune an RTL-SDR to about 921.2 MHz (2.4 MS/s, gain 28–33 dB) while you send broadcast UDP:

```bash
python3 -c 'import socket,time
s=socket.socket(socket.AF_INET,socket.SOCK_DGRAM); s.setsockopt(socket.SOL_SOCKET,socket.SO_BROADCAST,1)
end=time.time()+15
while time.time()<end: s.sendto(b"X"*1400,("10.42.0.255",9999))'
```

## Building by hand

`scripts/install.sh` is the reference. In short: clone `morse_driver` at `mm6108-2.3.0` with submodules, apply `patches/*.patch` with `patch -p1`, then

```bash
make KERNEL_SRC=/lib/modules/$(uname -r)/build CONFIG_WLAN_VENDOR_MORSE=m \
  CONFIG_MORSE_SPI=y CONFIG_MORSE_SDIO=n CONFIG_MORSE_USB=n \
  CONFIG_MORSE_VENDOR_COMMAND=y CONFIG_MORSE_USER_ACCESS=y CONFIG_MORSE_COUNTRY=US
```

Build `morse_cli` with `make CONFIG_MORSE_TRANS_NL80211=1 DEFAULT_INTERFACE_NAME=wlan1` (no extra quotes; the Makefile adds them; the bundled one is built this way, so pass `-i halow0`), and `hostapd_s1g` and `wpa_supplicant_s1g` from Morse Micro's `hostap` with `cp defconfig .config && make`.

To make a release tarball, run `./scripts/make-release.sh`. It bundles `morse_driver` into `src/` and writes `dist/a733-halow-v<VERSION>.tar.gz`.

## Sources and licences

- Driver: [MorseMicro/morse_driver](https://github.com/MorseMicro/morse_driver) (Dual BSD/GPL)
- Firmware and BCF: [MorseMicro/morse-firmware](https://github.com/MorseMicro/morse-firmware), redistributed unmodified under the Morse Micro Binary Distribution Licence (`firmware/LICENSE.morse-firmware`), for use only with Morse Micro HaLow hardware
- Tools: [MorseMicro/morse_cli](https://github.com/MorseMicro/morse_cli), [MorseMicro/hostap](https://github.com/MorseMicro/hostap) (BSD)
- The overlay, scripts and docs in this repo are GPL-2.0 (`LICENSE`).
