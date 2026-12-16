#!/usr/bin/env bash
# Remove what install.sh added (sources in WORKDIR are left alone).
set -euo pipefail
[[ $EUID -eq 0 ]] || { echo "run as root" >&2; exit 1; }
OVERLAY=sun60i-a733-morse-spi
modprobe -r morse 2>/dev/null || true
rm -f /lib/modules/"$(uname -r)"/updates/morse.ko /lib/modules/"$(uname -r)"/extra/morse.ko
depmod -a
rm -f /etc/modprobe.d/morse.conf /etc/modules-load.d/morse.conf
rm -f /etc/NetworkManager/conf.d/99-unmanaged-halow.conf
rm -f /boot/overlay-user/$OVERLAY.dtbo
sed -i "s/\b$OVERLAY\b//; s/^user_overlays=  */user_overlays=/; /^user_overlays= *$/d" /boot/armbianEnv.txt
rm -f /usr/local/bin/{morse_cli,morsectrl,hostapd_s1g,hostapd_cli_s1g,wpa_supplicant_s1g,wpa_cli_s1g,wpa_passphrase_s1g}
echo "Removed. /lib/firmware/morse and /etc/*_s1g.conf were kept. Reboot to drop the overlay."
