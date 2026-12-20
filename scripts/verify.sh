#!/usr/bin/env bash
# Health check for the MM6108 HaLow HAT on the Orange Pi 4 Pro.
HALOW_IF="${HALOW_IF:-wlan1}"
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
ip link show "$HALOW_IF" >/dev/null 2>&1 && ok "$HALOW_IF exists" || bad "$HALOW_IF missing"
if command -v morse_cli >/dev/null; then
	morse_cli -i "$HALOW_IF" version 2>&1 | sed 's/^/         /'
else
	bad "morse_cli not installed"
fi
echo; echo "Recent driver log:"; dmesg | grep -iE 'morse|mm6108' | tail -n 15
exit $fail
