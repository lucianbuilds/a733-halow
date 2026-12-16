#!/usr/bin/env bash
# Install a prebuilt release tarball. Run from inside the extracted folder:
#   sudo ./install-prebuilt.sh
set -euo pipefail
[[ $EUID -eq 0 ]] || { echo "run as root (sudo)" >&2; exit 1; }
cd "$(dirname "${BASH_SOURCE[0]}")"
COUNTRY="${COUNTRY:-US}"
BCF="${BCF:-bcf_mf08651_us.bin}"
HALOW_IF="${HALOW_IF:-wlan1}"
OVERLAY=sun60i-a733-morse-spi
want="$(cat KERNEL_RELEASE)"
if [[ "$(uname -r)" != "$want" ]]; then
	echo "This package was built for kernel $want but you are running $(uname -r)." >&2
	echo "Update Armbian to that kernel, or build from source with scripts/install.sh." >&2
	exit 1
fi
install -D -m 0644 modules/morse.ko "/lib/modules/$want/updates/morse.ko"
depmod -a "$want"
install -d /lib/firmware/morse
install -m 0644 firmware/* /lib/firmware/morse/
cat > /etc/modprobe.d/morse.conf <<CONF
options morse enable_ext_xtal_init=1 bcf=$BCF country=$COUNTRY
CONF
echo morse > /etc/modules-load.d/morse.conf
install -D -m 0644 overlay/$OVERLAY.dtbo /boot/overlay-user/$OVERLAY.dtbo
env=/boot/armbianEnv.txt
if grep -q '^user_overlays=' "$env"; then
	grep -Eq "^user_overlays=.*\b$OVERLAY\b" "$env" ||
		sed -i "s/^user_overlays=\(.*\)/user_overlays=\1 $OVERLAY/; s/^user_overlays= /user_overlays=/" "$env"
else
	echo "user_overlays=$OVERLAY" >> "$env"
fi
install -m 0755 bin/* /usr/local/bin/
ln -sf morse_cli /usr/local/bin/morsectrl
install -d /etc/NetworkManager/conf.d
printf '[keyfile]\nunmanaged-devices=interface-name:%s\n' "$HALOW_IF" > /etc/NetworkManager/conf.d/99-unmanaged-halow.conf
for f in configs/*; do [[ -e /etc/$(basename "$f") ]] || install -m 0600 "$f" /etc/; done
echo "Installed. Power off, fit the antenna, seat the HAT, boot, then run: sudo ./verify.sh"
