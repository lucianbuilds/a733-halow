#!/usr/bin/env bash
# Quick health check for the MM6108 on the Orange Pi 4 Pro.
HALOW_IF="${HALOW_IF:-wlan1}"
ok()   { printf '  [ok]   %s\n' "$*"; }
bad()  { printf '  [FAIL] %s\n' "$*"; fail=1; }
fail=0

grep -q sun60i-a733-morse-spi /boot/armbianEnv.txt 2>/dev/null && ok "overlay listed in armbianEnv.txt" || bad "overlay not in /boot/armbianEnv.txt"
if find /proc/device-tree -maxdepth 4 -name 'mm6108@0' 2>/dev/null | grep -q .; then
	ok "mm6108@0 present in live device tree"
else
	bad "mm6108@0 not in live device tree (overlay not applied?)"
fi
[[ -f /lib/firmware/morse/mm6108.bin ]] && ok "firmware present" || bad "/lib/firmware/morse/mm6108.bin missing"
lsmod | grep -q '^morse ' && ok "morse module loaded" || bad "morse module not loaded (try: sudo modprobe morse; dmesg | grep -i morse)"
ip link show "$HALOW_IF" >/dev/null 2>&1 && ok "$HALOW_IF exists" || bad "$HALOW_IF missing"
if command -v morse_cli >/dev/null; then
	morse_cli -i "$HALOW_IF" version 2>&1 | sed 's/^/         /'
else
	bad "morse_cli not installed"
fi
echo; echo "Recent driver log:"; dmesg | grep -iE 'morse|mm6108' | tail -n 15
exit $fail
