#!/usr/bin/env bash
# Install the prebuilt MM6108 Wi-Fi HaLow bundle on an Orange Pi 4 Pro
# running Armbian with kernel 6.6.98-vendor-sun60iw2.
#   sudo ./scripts/install.sh
#
# Optional: HALOW_AUTOSTART=ap|sta|none skips the "start at boot?" question.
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
