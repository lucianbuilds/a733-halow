#!/usr/bin/env bash
# Health check for the MM6108 HaLow HAT on the Orange Pi 4 Pro.
HALOW_IF="${HALOW_IF:-$(sed -n 's/^HALOW_IF=//p' /etc/default/halow 2>/dev/null)}"
HALOW_IF="${HALOW_IF:-halow0}"
fail=0
ok()  { printf '  [ok]   %s\n' "$*"; }
bad() { printf '  [FAIL] %s\n' "$*"; fail=1; }

grep -q sun60i-a733-morse-spi /boot/armbianEnv.txt 2>/dev/null && ok "overlay listed in armbianEnv.txt" || bad "overlay missing from /boot/armbianEnv.txt"
if find /proc/device-tree/ -maxdepth 4 -name 'mm6108@0' 2>/dev/null | grep -q .; then
	ok "mm6108@0 is in the live device tree"
else
	bad "mm6108@0 not in the live device tree (overlay not applied, reboot?)"
fi
[[ -f /lib/firmware/morse/mm6108.bin ]] && ok "firmware present" || bad "/lib/firmware/morse/mm6108.bin missing"
if command -v dkms >/dev/null && dkms status -m morse -k "$(uname -r)" 2>/dev/null | grep -q installed; then
	ok "morse.ko built by DKMS for $(uname -r)"
else
	bad "no DKMS build of morse for $(uname -r) (sudo dkms autoinstall, or run install.sh again)"
fi
lsmod | grep -q '^morse ' && ok "morse module loaded" || bad "morse module not loaded (sudo modprobe morse; dmesg | grep -i morse)"
# Check the driver behind the name: the onboard Wi-Fi may hold a wlanN name.
if_driver() { basename "$(readlink -f "/sys/class/net/$1/device/driver")"; }
if [[ ! -e /sys/class/net/$HALOW_IF ]]; then
	bad "$HALOW_IF missing"
	for i in /sys/class/net/*; do
		[[ $(if_driver "${i##*/}") == morse_spi ]] && echo "         the HaLow radio is currently named ${i##*/} (reboot after installing to rename it)"
	done
elif [[ $(if_driver "$HALOW_IF") == morse_spi ]]; then
	ok "$HALOW_IF is the HaLow radio"
else
	bad "$HALOW_IF is not the HaLow radio (driver: $(if_driver "$HALOW_IF"))"
fi
if systemctl is-enabled --quiet halow 2>/dev/null; then
	systemctl is-active --quiet halow && ok "halow.service running" || bad "halow.service enabled but not running (journalctl -u halow -b)"
fi
if command -v morse_cli >/dev/null; then
	ver="$(morse_cli -i "$HALOW_IF" version 2>&1)"
	grep -q '^FW Version:' <<< "$ver" && ok "firmware answers" || bad "no firmware version from $HALOW_IF"
	sed 's/^/         /' <<< "$ver"
else
	bad "morse_cli not installed"
fi
echo; echo "Recent driver log:"; dmesg | grep -iE 'morse|mm6108' | grep -v ' : ' | tail -n 15
exit $fail
