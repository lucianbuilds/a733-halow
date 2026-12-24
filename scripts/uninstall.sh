#!/usr/bin/env bash
# Remove everything scripts/install.sh added, except /etc/*_s1g.conf.
set -euo pipefail
[[ $EUID -eq 0 ]] || { echo "run as root (sudo)" >&2; exit 1; }
OVERLAY=sun60i-a733-morse-spi
# shellcheck source=scripts/extlinux.sh
. "$(dirname "${BASH_SOURCE[0]}")/extlinux.sh"
systemctl disable --now halow.service 2>/dev/null || true
rm -f /etc/systemd/system/halow.service /usr/local/sbin/halow-up /etc/default/halow
systemctl daemon-reload
rm -rf /var/lib/halow
modprobe -r morse 2>/dev/null || true
for v in $(dkms status -m morse 2>/dev/null | sed -n 's|^morse/\([^,:]*\).*|\1|p' | sort -u); do
	dkms remove -m morse -v "$v" --all || true
	rm -rf "/usr/src/morse-$v"
done
rm -f /lib/modules/*/updates/morse.ko; depmod -a
rm -f /etc/systemd/network/10-halow.link; udevadm control --reload 2>/dev/null || true
rm -f /etc/modprobe.d/morse.conf /etc/NetworkManager/conf.d/99-unmanaged-halow.conf
rm -f /lib/firmware/morse/{mm6108.bin,bcf_HC01P-V2.bin,bcf_custom.bin,bcf_default.bin,LICENSE.morse-firmware}
rmdir /lib/firmware/morse 2>/dev/null || true
rm -f "/boot/overlay-user/$OVERLAY.dtbo" "/boot/overlay-user/$OVERLAY.dts" /etc/halow-pinout.conf
if [[ -f /boot/armbianEnv.txt ]]; then
	sed -i "s/ *\b$OVERLAY\b//; /^user_overlays= *$/d" /boot/armbianEnv.txt
elif [[ -f $EXTLINUX ]]; then
	halow_fdt="$(extlinux_fdt "$HALOW_LABEL")"
	extlinux_remove
	# Only after the boot entry that uses it is gone.
	[[ -z $halow_fdt ]] || rm -f "/boot/${halow_fdt##*/}"
fi
rm -f /usr/local/bin/{morse_cli,morsectrl,hostapd_s1g,hostapd_cli_s1g,wpa_supplicant_s1g,wpa_cli_s1g}
echo "Removed. Reboot to drop the overlay."
