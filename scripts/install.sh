#!/usr/bin/env bash
# Install Wi-Fi HaLow (MM6108) support on an Orange Pi 4 Pro running Armbian.
#   sudo ./scripts/install.sh
#
# The morse.ko driver is built on the board with DKMS, so it is rebuilt
# automatically when the kernel is updated.
#
# Optional settings:
#   HALOW_AUTOSTART=ap|sta|none   skip the "start at boot?" question
#   HALOW_COUNTRY=US              regulatory country written to morse.conf
#   MORSE_DRIVER_SRC=/path        use this morse_driver checkout instead of
#                                 src/morse_driver or a fresh clone
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

MORSE_TAG="mm6108-2.3.0"
DKMS_NAME="morse"
DKMS_VER="2.3.0"
KREL_TESTED="6.6.98-vendor-sun60iw2"
KREL="$(uname -r)"
OVERLAY="sun60i-a733-morse-spi"
ENV_FILE="/boot/armbianEnv.txt"
COUNTRY="${HALOW_COUNTRY:-US}"

die() { echo "error: $*" >&2; exit 1; }
[[ $EUID -eq 0 ]] || die "run as root (sudo)"
[[ "$(uname -m)" == aarch64 ]] || die "run this on the Orange Pi (aarch64)"
[[ -f $ENV_FILE ]] || die "$ENV_FILE not found; this bundle targets Armbian"
[[ $COUNTRY =~ ^[A-Z]{2}$ ]] || die "HALOW_COUNTRY must be a two-letter code such as US"
if [[ $KREL != "$KREL_TESTED" ]]; then
	echo "warning: tested on $KREL_TESTED, this board runs $KREL. DKMS will try to build for it anyway."
fi

echo "==> Build tools and kernel headers"
apt-get update
apt-get install -y --no-install-recommends dkms build-essential bc patch git ca-certificates
if [[ ! -e /lib/modules/$KREL/build/Makefile ]]; then
	apt-get install -y linux-headers-vendor-sun60iw2 || apt-get install -y "linux-headers-$KREL" || true
fi
[[ -e /lib/modules/$KREL/build/Makefile ]] ||
	die "no kernel headers for $KREL. Run 'sudo apt upgrade', reboot so the running kernel matches the headers, then run this again."

echo "==> Runtime libraries"
apt-get install -y --no-install-recommends libnl-3-200 libnl-genl-3-200 libnl-route-3-200 libusb-1.0-0 libssl3t64 2>/dev/null ||
	apt-get install -y --no-install-recommends libnl-3-200 libnl-genl-3-200 libnl-route-3-200 libusb-1.0-0 libssl3

echo "==> Kernel module (DKMS: $DKMS_NAME/$DKMS_VER)"
src="${MORSE_DRIVER_SRC:-}"
if [[ -z $src && -f src/morse_driver/spi.c ]]; then
	src=src/morse_driver
elif [[ -z $src ]]; then
	src="$(mktemp -d)/morse_driver"
	git -c advice.detachedHead=false clone -q --depth 1 --branch "$MORSE_TAG" --recurse-submodules --shallow-submodules \
		https://github.com/MorseMicro/morse_driver.git "$src"
fi
[[ -f $src/spi.c && -f $src/mmrc-submodule/src/core/mmrc.c ]] || die "$src is not a complete morse_driver checkout (submodule missing?)"

# Drop an older DKMS registration and the v1.0.0 prebuilt module.
for v in $(dkms status -m "$DKMS_NAME" 2>/dev/null | sed -n "s|^$DKMS_NAME/\([^,:]*\).*|\1|p" | sort -u); do
	dkms remove -m "$DKMS_NAME" -v "$v" --all || true
done
rm -f /lib/modules/*/updates/morse.ko

dest="/usr/src/$DKMS_NAME-$DKMS_VER"
rm -rf "$dest"
install -d "$dest"
tar -C "$src" --exclude=.git -cf - . | tar -C "$dest" -xf -
for p in patches/*.patch; do
	patch -d "$dest" -p1 --forward --quiet < "$p" || die "patch did not apply: $p"
done
sed "s/@PKGVER@/$DKMS_VER/" dkms/dkms.conf > "$dest/dkms.conf"

dkms add -m "$DKMS_NAME" -v "$DKMS_VER"
dkms build -m "$DKMS_NAME" -v "$DKMS_VER" -k "$KREL" ||
	die "DKMS build failed; see /var/lib/dkms/$DKMS_NAME/$DKMS_VER/build/make.log"
dkms install -m "$DKMS_NAME" -v "$DKMS_VER" -k "$KREL" --force
modinfo -k "$KREL" -F filename morse

install -d /etc/modprobe.d
sed "s/^options morse .*/& country=$COUNTRY/" etc/modprobe.d/morse.conf > /etc/modprobe.d/morse.conf

echo "==> Firmware"
install -d /lib/firmware/morse
install -m 0644 firmware/mm6108.bin firmware/bcf_HC01P-V2.bin firmware/LICENSE.morse-firmware /lib/firmware/morse/
ln -sf bcf_HC01P-V2.bin /lib/firmware/morse/bcf_default.bin

echo "==> Device tree overlay"
install -D -m 0644 "overlay/$OVERLAY.dtbo" "/boot/overlay-user/$OVERLAY.dtbo"
if grep -q '^user_overlays=' "$ENV_FILE"; then
	grep -Eq "^user_overlays=.*\b$OVERLAY\b" "$ENV_FILE" ||
		sed -i "s/^user_overlays=\(.*\)/user_overlays=\1 $OVERLAY/; s/^user_overlays= /user_overlays=/" "$ENV_FILE"
else
	echo "user_overlays=$OVERLAY" >> "$ENV_FILE"
fi

echo "==> Userspace tools"
install -m 0755 bin/* /usr/local/bin/
ln -sf morse_cli /usr/local/bin/morsectrl

echo "==> NetworkManager and example configs"
install -D -m 0644 etc/NetworkManager/conf.d/99-unmanaged-halow.conf /etc/NetworkManager/conf.d/99-unmanaged-halow.conf
systemctl reload NetworkManager 2>/dev/null || true
for f in configs/*.conf; do
	[[ -e /etc/$(basename "$f") ]] || install -m 0600 "$f" /etc/
done

echo "==> Startup service (optional)"
install -m 0755 sbin/halow-up /usr/local/sbin/halow-up
install -m 0644 etc/systemd/system/halow.service /etc/systemd/system/halow.service
[[ -e /etc/default/halow ]] || install -m 0644 etc/default/halow /etc/default/halow
systemctl daemon-reload

mode="${HALOW_AUTOSTART:-}"
if [[ -z $mode && -t 0 ]]; then
	echo
	echo "Start Wi-Fi HaLow automatically at boot?"
	echo "  1) No (default)"
	echo "  2) Yes, as an access point  (uses /etc/hostapd_s1g.conf)"
	echo "  3) Yes, as a station        (uses /etc/wpa_supplicant_s1g.conf)"
	read -r -p "Choose [1-3]: " ans || ans=1
	case "$ans" in 2) mode=ap ;; 3) mode=sta ;; *) mode=none ;; esac
fi
case "${mode:-none}" in
ap | sta)
	sed -i "s/^HALOW_MODE=.*/HALOW_MODE=$mode/" /etc/default/halow
	systemctl enable halow.service
	echo "halow.service enabled in $mode mode. Edit /etc/default/halow and the $([[ $mode == ap ]] && echo hostapd_s1g || echo wpa_supplicant_s1g).conf SSID and password before rebooting."
	;;
none)
	echo "Not enabled. Turn it on later with: sudo systemctl enable --now halow"
	;;
*)
	die "HALOW_AUTOSTART must be ap, sta or none"
	;;
esac

echo
echo "Installed. Power off, fit the antenna, seat the HAT, boot, then run: sudo ./scripts/verify.sh"
