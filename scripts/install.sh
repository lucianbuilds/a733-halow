#!/usr/bin/env bash
# Install the Morse Micro MM6108 (Heltec HT-HC01P) Wi-Fi HaLow stack on an
# Orange Pi 4 Pro (Allwinner A733) running Armbian with the vendor 6.6 kernel.
#
#   sudo ./scripts/install.sh            # everything
#   sudo ./scripts/install.sh driver     # only one stage
#
# Stages: deps firmware driver overlay tools config
# Environment overrides:
#   MORSE_TAG   Morse Micro release tag        (default mm6108-2.3.0)
#   COUNTRY     regulatory country code        (default US)
#   BCF         board config file in morse-firmware/bcf/morsemicro (default bcf_mf08651_us.bin)
#   HALOW_IF    interface name used by morse_cli and NetworkManager rule (default wlan1)
#   WORKDIR     where sources are cloned        (default /usr/local/src/a733-halow)
set -euo pipefail

MORSE_TAG="${MORSE_TAG:-mm6108-2.3.0}"
COUNTRY="${COUNTRY:-US}"
BCF="${BCF:-bcf_mf08651_us.bin}"
HALOW_IF="${HALOW_IF:-wlan1}"
WORKDIR="${WORKDIR:-/usr/local/src/a733-halow}"
GH="https://github.com/MorseMicro"
REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
KREL="$(uname -r)"
KSRC="/lib/modules/${KREL}/build"
OVERLAY=sun60i-a733-morse-spi

log() { printf '\n==> %s\n' "$*"; }
die() { printf 'error: %s\n' "$*" >&2; exit 1; }

[[ $EUID -eq 0 ]] || die "run as root (sudo)"
[[ "$(uname -m)" == aarch64 ]] || die "this must run on the Orange Pi (aarch64)"

clone() { # clone <repo> <dir>
	local repo=$1 dir=$2
	if [[ -d "$dir/.git" ]]; then
		git -C "$dir" fetch -q --depth 1 origin tag "$MORSE_TAG"
		git -C "$dir" checkout -q -f "$MORSE_TAG"
	else
		git clone -q --depth 1 --branch "$MORSE_TAG" "$GH/$repo.git" "$dir"
	fi
}

stage_deps() {
	log "Installing build dependencies and kernel headers"
	apt-get update
	apt-get install -y \
		linux-headers-vendor-sun60iw2 \
		git build-essential bc bison flex \
		libssl-dev libelf-dev device-tree-compiler gpiod \
		libnl-3-dev libnl-genl-3-dev libnl-route-3-dev \
		libusb-1.0-0-dev libdbus-1-dev pkg-config
	[[ -e "$KSRC/Makefile" ]] || die "$KSRC is missing. Run 'apt upgrade' and reboot so the running kernel matches the installed headers."
}

stage_firmware() {
	log "Installing MM6108 firmware and BCF ($MORSE_TAG, $BCF)"
	clone morse-firmware "$WORKDIR/morse-firmware"
	install -d /lib/firmware/morse
	install -m 0644 "$WORKDIR/morse-firmware/firmware/mm6108.bin" /lib/firmware/morse/
	install -m 0644 "$WORKDIR/morse-firmware/bcf/morsemicro/$BCF" /lib/firmware/morse/
	install -m 0644 "$WORKDIR/morse-firmware/firmware/LICENSE" /lib/firmware/morse/LICENSE.morse
}

stage_driver() {
	log "Building morse.ko for $KREL"
	clone morse_driver "$WORKDIR/morse_driver"
	cd "$WORKDIR/morse_driver"
	git submodule update -q --init --depth 1
	for p in "$REPO_DIR"/patches/*.patch; do
		if git apply --check "$p" 2>/dev/null; then
			git apply "$p"
		else
			git apply --reverse --check "$p" 2>/dev/null || die "patch does not apply: $p"
		fi
	done
	# The vendor kernel's gcc emits warnings Morse never saw; don't fail on them.
	sed -i 's/ -Werror//' Makefile
	local opts=(
		KERNEL_SRC="$KSRC"
		CONFIG_WLAN_VENDOR_MORSE=m
		CONFIG_MORSE_SPI=y
		CONFIG_MORSE_SDIO=n
		CONFIG_MORSE_USB=n
		CONFIG_MORSE_VENDOR_COMMAND=y
		CONFIG_MORSE_USER_ACCESS=y
		CONFIG_MORSE_COUNTRY="$COUNTRY"
	)
	make -j"$(nproc)" "${opts[@]}"
	make "${opts[@]}" modules_install
	depmod -a "$KREL"

	cat > /etc/modprobe.d/morse.conf <<CONF
# Heltec HT-HC01P uses an external crystal; without this CMD63 fails with -ECOMM (-70).
options morse enable_ext_xtal_init=1 bcf=$BCF country=$COUNTRY
CONF
	echo morse > /etc/modules-load.d/morse.conf
}

stage_overlay() {
	log "Installing device tree overlay $OVERLAY"
	local env=/boot/armbianEnv.txt
	[[ -f $env ]] || die "$env not found (is this Armbian?)"
	install -d /boot/overlay-user
	dtc -q -@ -I dts -O dtb -o "/boot/overlay-user/$OVERLAY.dtbo" "$REPO_DIR/dts/$OVERLAY.dts"
	if grep -q '^user_overlays=' "$env"; then
		grep -Eq "^user_overlays=.*\b$OVERLAY\b" "$env" ||
			sed -i "s/^user_overlays=\(.*\)/user_overlays=\1 $OVERLAY/; s/^user_overlays= /user_overlays=/" "$env"
	else
		echo "user_overlays=$OVERLAY" >> "$env"
	fi
	grep '^user_overlays=' "$env"
}

stage_tools() {
	log "Building morse_cli, hostapd_s1g and wpa_supplicant_s1g"
	clone morse_cli "$WORKDIR/morse_cli"
	make -C "$WORKDIR/morse_cli" -j"$(nproc)" CONFIG_MORSE_TRANS_NL80211=1 DEFAULT_INTERFACE_NAME="$HALOW_IF"
	install -m 0755 "$WORKDIR/morse_cli/morse_cli" /usr/local/bin/
	ln -sf morse_cli /usr/local/bin/morsectrl

	clone hostap "$WORKDIR/hostap"
	cd "$WORKDIR/hostap/hostapd"
	cp defconfig .config
	make -j"$(nproc)"
	install -m 0755 hostapd_s1g hostapd_cli_s1g /usr/local/bin/
	cd "$WORKDIR/hostap/wpa_supplicant"
	cp defconfig .config
	make -j"$(nproc)" EXTRA_CFLAGS="-Wno-deprecated-declarations"
	install -m 0755 wpa_supplicant_s1g wpa_cli_s1g wpa_passphrase_s1g /usr/local/bin/
}

stage_config() {
	log "Keeping NetworkManager away from $HALOW_IF"
	install -d /etc/NetworkManager/conf.d
	cat > /etc/NetworkManager/conf.d/99-unmanaged-halow.conf <<CONF
[keyfile]
unmanaged-devices=interface-name:$HALOW_IF
CONF
	systemctl reload NetworkManager 2>/dev/null || true
	for f in hostapd_s1g.conf wpa_supplicant_s1g.conf; do
		[[ -e /etc/$f ]] || install -m 0600 "$REPO_DIR/configs/$f" "/etc/$f"
	done
}

stages=("$@")
[[ ${#stages[@]} -gt 0 ]] || stages=(deps firmware driver overlay tools config)
install -d "$WORKDIR"
for s in "${stages[@]}"; do
	declare -F "stage_$s" >/dev/null || die "unknown stage: $s"
	"stage_$s"
done

log "Done. Power off, fit the antenna, seat the HAT, boot, then run: sudo ./scripts/verify.sh"
