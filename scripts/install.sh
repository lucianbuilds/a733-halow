#!/usr/bin/env bash
# Install the prebuilt MM6108 Wi-Fi HaLow bundle on an Orange Pi 4 Pro
# running Armbian with kernel 6.6.98-vendor-sun60iw2.
#   sudo ./scripts/install.sh
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

KREL_BUILT="6.6.98-vendor-sun60iw2"
OVERLAY="sun60i-a733-morse-spi"
ENV_FILE="/boot/armbianEnv.txt"

die() { echo "error: $*" >&2; exit 1; }
[[ $EUID -eq 0 ]] || die "run as root (sudo)"
[[ "$(uname -m)" == aarch64 ]] || die "run this on the Orange Pi (aarch64)"
[[ -f $ENV_FILE ]] || die "$ENV_FILE not found; this bundle targets Armbian"
if [[ "$(uname -r)" != "$KREL_BUILT" ]]; then
	die "morse.ko was built for $KREL_BUILT but this board runs $(uname -r)"
fi

echo "==> Runtime libraries"
apt-get install -y --no-install-recommends libnl-3-200 libnl-genl-3-200 libnl-route-3-200 libusb-1.0-0 libssl3t64 2>/dev/null ||
	apt-get install -y --no-install-recommends libnl-3-200 libnl-genl-3-200 libnl-route-3-200 libusb-1.0-0 libssl3

echo "==> Kernel module"
install -D -m 0644 modules/morse.ko "/lib/modules/$KREL_BUILT/updates/morse.ko"
depmod -a "$KREL_BUILT"
install -D -m 0644 etc/modprobe.d/morse.conf /etc/modprobe.d/morse.conf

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

echo
echo "Installed. Power off, fit the antenna, seat the HAT, boot, then run: sudo ./scripts/verify.sh"
