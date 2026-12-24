#!/usr/bin/env bash
# Install Wi-Fi HaLow (MM6108) support on an Orange Pi 4 Pro running Armbian or
# Orange Pi's own Linux 6.18 image.
#   sudo ./scripts/install.sh
#
# The morse.ko driver is built on the board with DKMS, so it is rebuilt
# automatically when the kernel is updated.
#
# Optional settings:
#   HALOW_AUTOSTART=ap|sta|none   skip the "start at boot?" question
#   HALOW_COUNTRY=US              regulatory country written to morse.conf
#   HALOW_PINOUT=hat|custom       skip the "which hardware?" question
#   HALOW_SPI_BUS, HALOW_PIN_SCLK, _MOSI, _MISO, _CS, _RESET, _WAKE, _BUSY,
#   _IRQ, HALOW_SPI_MHZ, HALOW_EXT_XTAL=y|n, HALOW_BCF=/path.bin
#                                 answers for the custom pinout questions
#   MORSE_DRIVER_SRC=/path        use this morse_driver checkout instead of
#                                 src/morse_driver or a fresh clone
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

MORSE_TAG="mm6108-2.3.0"
DKMS_NAME="morse"
DKMS_VER="2.3.0"
KREL_TESTED="6.6.98-vendor-sun60iw2 6.18.67-sun60iw2-sun60iw2"
KREL="$(uname -r)"
OVERLAY="sun60i-a733-morse-spi"
ENV_FILE="/boot/armbianEnv.txt"
COUNTRY="${HALOW_COUNTRY:-US}"

die() { echo "error: $*" >&2; exit 1; }
[[ $EUID -eq 0 ]] || die "run as root (sudo)"
[[ "$(uname -m)" == aarch64 ]] || die "run this on the Orange Pi (aarch64)"
# shellcheck source=scripts/extlinux.sh
. scripts/extlinux.sh
if [[ -f $ENV_FILE ]]; then
	boot=armbian
elif [[ -f $EXTLINUX ]]; then
	# Orange Pi's own image: no overlay support, so the overlay is merged into a
	# copy of the board's device tree and booted from its own menu entry.
	boot=extlinux
	base_fdt="$(extlinux_fdt "$(extlinux_base)")"
	[[ -n $base_fdt ]] || die "no 'fdt' line in the default entry of $EXTLINUX"
	base_dtb="$base_fdt"
	[[ -f $base_dtb ]] || base_dtb="/boot$base_fdt" # /boot on its own partition
	[[ -f $base_dtb ]] || die "device tree $base_fdt from $EXTLINUX not found"
else
	die "neither $ENV_FILE (Armbian) nor $EXTLINUX (Orange Pi image) found; this system is not supported"
fi
[[ $COUNTRY =~ ^[A-Z]{2}$ ]] || die "HALOW_COUNTRY must be a two-letter code such as US"
if [[ " $KREL_TESTED " != *" $KREL "* ]]; then
	echo "warning: tested on $KREL_TESTED, this board runs $KREL. DKMS will try to build for it anyway."
fi

# ---------------------------------------------------------------------------
# Pinout: the Heltec HAT preset, or a custom pinout typed in pin by pin.
# Asked first so the long build below runs unattended.
# ---------------------------------------------------------------------------
PINOUT_FILE="/etc/halow-pinout.conf"

# HAT values, used as the defaults for a custom pinout.
# shellcheck disable=SC2034  # read through ${!def_name} in ask()
def_SPI_BUS=3 def_PIN_SCLK=PE1 def_PIN_MOSI=PE2 def_PIN_MISO=PE3 def_PIN_CS=PE12 \
	def_PIN_RESET=PD0 def_PIN_WAKE=PB3 def_PIN_BUSY=PE4 def_PIN_IRQ=PD23 \
	def_SPI_MHZ=20 def_EXT_XTAL=y def_BCF=

# A previous custom install becomes the new defaults.
if [[ -r $PINOUT_FILE ]]; then
	while IFS='=' read -r k v; do
		[[ $k =~ ^HALOW_(SPI_BUS|PIN_[A-Z]+|SPI_MHZ|EXT_XTAL|BCF)$ ]] && printf -v "def_${k#HALOW_}" %s "$v"
	done < "$PINOUT_FILE"
fi

# ask VAR "question" check-regex "error text"
#   Uses $VAR if it is set in the environment, otherwise prompts. Enter, or no
#   terminal, takes the default (def_*: the HAT value or the last custom install).
ask() {
	local var=$1 q=$2 re=$3 err=$4 key=${1#HALOW_} ans
	local def_name="def_$key"
	local given=${!var+set}
	ans="${!var:-}"
	while :; do
		if [[ -z $given && -t 0 ]]; then
			read -r -p "  $q [${!def_name}]: " ans || die "no answer for: $q"
			ans="${ans:-${!def_name}}"
		elif [[ -z $given ]]; then
			ans="${!def_name}"
		fi
		[[ $var == HALOW_BCF ]] || ans="${ans^^}"
		if [[ $ans =~ $re ]]; then
			printf -v "$var" %s "$ans"
			return
		fi
		echo "    '$ans': $err"
		[[ -t 0 ]] || die "$var=$ans: $err"
		given=
	done
}

# How the overlay refers to the board's device tree. Armbian's has labels. Orange
# Pi's has none, so use_paths() switches to full paths and the pio phandle.
use_labels() {
	pio="&pio"
	t_default="target = <&spi${HALOW_SPI_BUS}_pin_default>"
	t_sleep="target = <&spi${HALOW_SPI_BUS}_pin_sleep>"
	t_spi="target = <&spi$HALOW_SPI_BUS>"
}
use_paths() { # DTB
	local spi pc p
	spi="$(fdtget -t s "$1" /aliases "spi$HALOW_SPI_BUS")" || die "$1 has no spi$HALOW_SPI_BUS"
	pc="${spi%/*}/pinctrl@2000000"
	pio="$(fdtget -t u "$1" "$pc" phandle)" || die "$1 has no pin controller at $pc"
	for p in default sleep; do
		fdtget -p "$1" "$pc/spi${HALOW_SPI_BUS}_pin_$p" >/dev/null 2>&1 ||
			die "$1 has no spi${HALOW_SPI_BUS}_pin_$p, so spi$HALOW_SPI_BUS can't be used"
	done
	t_default="target-path = \"$pc/spi${HALOW_SPI_BUS}_pin_default\""
	t_sleep="target-path = \"$pc/spi${HALOW_SPI_BUS}_pin_sleep\""
	t_spi="target-path = \"$spi\""
}

# PD23 -> "<&pio 3 23 0>" (Allwinner bank number: PA=0, PB=1, ...)
gpio_ref() {
	local bank=${1:1:1} num=${1:2}
	printf '<%s %d %d 0>' "$pio" $(($(printf '%d' "'$bank") - 65)) "$num"
}

# Overlay for the custom pinout; same layout as dts/sun60i-a733-morse-spi.dts.
custom_dts() {
	local spi_pins="\"$HALOW_PIN_SCLK\", \"$HALOW_PIN_MOSI\", \"$HALOW_PIN_MISO\", \"$HALOW_PIN_CS\""
	cat <<EOF
// Generated by a733-halow install.sh ($pinout pinout). Rerun the installer to change it.
/dts-v1/;
/plugin/;

/ {
	compatible = "allwinner,sun60i-a733";

	fragment@0 {
		$t_default;
		__overlay__ {
			pins = $spi_pins;
		};
	};

	fragment@1 {
		$t_sleep;
		__overlay__ {
			pins = $spi_pins;
		};
	};

	fragment@2 {
		$t_spi;
		__overlay__ {
			status = "okay";
			sunxi,spi-num-cs = <1>;
			#address-cells = <1>;
			#size-cells = <0>;

			spidev@0 {
				status = "disabled";
			};

			spidev@1 {
				status = "disabled";
			};

			mm6108: mm6108@0 {
				compatible = "morsemicro,mm6108-spi";
				reg = <0>;
				spi-max-frequency = <$((HALOW_SPI_MHZ * 1000000))>;
				reset-gpios = $(gpio_ref "$HALOW_PIN_RESET");
				power-gpios = $(gpio_ref "$HALOW_PIN_WAKE"), $(gpio_ref "$HALOW_PIN_BUSY");
				spi-irq-gpios = $(gpio_ref "$HALOW_PIN_IRQ");
				status = "okay";
			};
		};
	};
};
EOF
}

PIN_RE='^P[A-K]([0-9]|[12][0-9]|3[01])$'
PIN_ERR="not a pin name such as PE1 or PD23 (banks PA to PK, pins 0 to 31)"

pinout="${HALOW_PINOUT:-}"
if [[ -z $pinout && -t 0 ]]; then
	echo
	echo "Which HaLow hardware is fitted?"
	echo "  1) Heltec HT-HC01P V2 HAT on the 40-pin header (default, pins preset)"
	echo "  2) Custom pinout (you type each pin)"
	read -r -p "Choose [1-2]: " ans || ans=1
	case "$ans" in 2) pinout=custom ;; *) pinout=hat ;; esac
fi
pinout="${pinout:-hat}"

case "$pinout" in
hat)
	echo "==> Pinout: Heltec HAT (spi3 PE1/PE2/PE3, CS0 PE12, RESET PD0, WAKE PB3, BUSY PE4, IRQ PD23)"
	HALOW_SPI_BUS=3 HALOW_PIN_SCLK=PE1 HALOW_PIN_MOSI=PE2 HALOW_PIN_MISO=PE3 HALOW_PIN_CS=PE12
	HALOW_PIN_RESET=PD0 HALOW_PIN_WAKE=PB3 HALOW_PIN_BUSY=PE4 HALOW_PIN_IRQ=PD23 HALOW_SPI_MHZ=20
	HALOW_EXT_XTAL=y
	HALOW_BCF=
	;;
custom)
	echo
	echo "Custom pinout. Use A733 pin names (PE1, PD23 ...), not header pin numbers."
	echo "SCLK, MOSI, MISO and CS must be pins that the chosen SPI controller can mux to."
	echo "Press Enter to keep the value in brackets."
	ask HALOW_SPI_BUS "SPI controller number (spiN)" '^[0-9]$' "enter a single digit, for example 3"
	ask HALOW_PIN_SCLK "SPI SCLK pin" "$PIN_RE" "$PIN_ERR"
	ask HALOW_PIN_MOSI "SPI MOSI pin" "$PIN_RE" "$PIN_ERR"
	ask HALOW_PIN_MISO "SPI MISO pin" "$PIN_RE" "$PIN_ERR"
	ask HALOW_PIN_CS "SPI CS0 (chip select) pin" "$PIN_RE" "$PIN_ERR"
	ask HALOW_PIN_RESET "RESET pin" "$PIN_RE" "$PIN_ERR"
	ask HALOW_PIN_WAKE "WAKE pin" "$PIN_RE" "$PIN_ERR"
	ask HALOW_PIN_BUSY "BUSY pin" "$PIN_RE" "$PIN_ERR"
	ask HALOW_PIN_IRQ "IRQ pin" "$PIN_RE" "$PIN_ERR"
	ask HALOW_SPI_MHZ "SPI clock in MHz" '^([1-9]|[1-4][0-9]|50)$' "enter a whole number from 1 to 50"
	ask HALOW_EXT_XTAL "Module uses an external crystal (enable_ext_xtal_init) y/n" '^[YN]$' "answer y or n"
	ask HALOW_BCF "Board config (BCF) file, empty for the bundled HC01P-V2 one" '^$|^/.+\.bin$' "give an absolute path to a .bin file, or leave it empty"
	[[ -z $HALOW_BCF || -f $HALOW_BCF ]] || die "BCF file not found: $HALOW_BCF"

	pins=("$HALOW_PIN_SCLK" "$HALOW_PIN_MOSI" "$HALOW_PIN_MISO" "$HALOW_PIN_CS"
		"$HALOW_PIN_RESET" "$HALOW_PIN_WAKE" "$HALOW_PIN_BUSY" "$HALOW_PIN_IRQ")
	dup="$(printf '%s\n' "${pins[@]}" | sort | uniq -d | tr '\n' ' ')"
	[[ -z $dup ]] || die "each signal needs its own pin; used more than once: $dup"

	# The overlay patches these labels in the board's device tree.
	syms=/sys/firmware/devicetree/base/__symbols__
	if [[ $boot == extlinux ]]; then
		: # use_paths checks the board's device tree instead
	elif [[ -d $syms ]]; then
		for l in pio "spi$HALOW_SPI_BUS" "spi${HALOW_SPI_BUS}_pin_default" "spi${HALOW_SPI_BUS}_pin_sleep"; do
			[[ -e $syms/$l ]] || die "the running device tree has no '$l' label, so spi$HALOW_SPI_BUS can't be used with this overlay"
		done
	else
		echo "warning: $syms not found, can't check that spi$HALOW_SPI_BUS exists"
	fi

	echo
	echo "  spi$HALOW_SPI_BUS  SCLK $HALOW_PIN_SCLK  MOSI $HALOW_PIN_MOSI  MISO $HALOW_PIN_MISO  CS0 $HALOW_PIN_CS  @ $HALOW_SPI_MHZ MHz"
	echo "  RESET $HALOW_PIN_RESET  WAKE $HALOW_PIN_WAKE  BUSY $HALOW_PIN_BUSY  IRQ $HALOW_PIN_IRQ  ext crystal $HALOW_EXT_XTAL"
	echo "  BCF ${HALOW_BCF:-bundled bcf_HC01P-V2.bin}"
	if [[ -t 0 ]]; then
		read -r -p "Use this pinout? [Y/n]: " ans || ans=y
		[[ ${ans:-y} =~ ^[Yy] ]] || die "cancelled; run the installer again to re-enter the pins"
	fi
	;;
*)
	die "HALOW_PINOUT must be hat or custom"
	;;
esac

echo "==> Build tools and kernel headers"
apt-get update
apt-get install -y --no-install-recommends dkms build-essential bc patch git ca-certificates
if [[ $pinout == custom || $boot == extlinux ]]; then
	apt-get install -y --no-install-recommends device-tree-compiler
fi
if [[ ! -e /lib/modules/$KREL/build/Makefile ]]; then
	# Orange Pi's images ship the matching headers as a package in /opt.
	for deb in /opt/linux-headers-*.deb; do
		[[ -f $deb ]] && dpkg-deb -c "$deb" | grep "/usr/src/linux-headers-$KREL/Makefile$" >/dev/null || continue
		dpkg -i "$deb"
		[[ -e /lib/modules/$KREL/build ]] || ln -s "/usr/src/linux-headers-$KREL" "/lib/modules/$KREL/build"
		break
	done
fi
if [[ ! -e /lib/modules/$KREL/build/Makefile ]]; then
	apt-get install -y linux-headers-vendor-sun60iw2 || apt-get install -y "linux-headers-$KREL" || true
fi
[[ -e /lib/modules/$KREL/build/Makefile ]] ||
	die "no kernel headers for $KREL. Run 'sudo apt upgrade', reboot so the running kernel matches the headers, then run this again."

# Those headers were built on a PC: the two helper programs a module build runs
# are x86-64 and fail here with "Exec format error". Rebuild them from the
# sources in the same package. ELF machine type b7 is aarch64.
kdir="$(readlink -f "/lib/modules/$KREL/build")"
is_foreign() { [[ -f $1 && $(od -An -tx1 -j18 -N1 "$1" | tr -d ' ') != b7 ]]; }
if is_foreign "$kdir/scripts/basic/fixdep" || is_foreign "$kdir/scripts/mod/modpost"; then
	echo "==> Rebuilding the kernel header tools for this board"
	(
		cd "$kdir/scripts"
		gcc -O2 -Iinclude -o basic/fixdep.new basic/fixdep.c
		gcc -O2 -Iinclude -Imod -o mod/modpost.new mod/{modpost,file2alias,sumversion,symsearch}.c
		mv basic/fixdep.new basic/fixdep
		mv mod/modpost.new mod/modpost
	) || die "could not rebuild the header tools in $kdir/scripts"
fi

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
xtal=1
[[ ${HALOW_EXT_XTAL,,} == y ]] || xtal=0
sed "s/enable_ext_xtal_init=[01]/enable_ext_xtal_init=$xtal/; s/^options morse .*/& country=$COUNTRY/" \
	etc/modprobe.d/morse.conf > /etc/modprobe.d/morse.conf

echo "==> Firmware"
install -d /lib/firmware/morse
install -m 0644 firmware/mm6108.bin firmware/bcf_HC01P-V2.bin firmware/LICENSE.morse-firmware /lib/firmware/morse/
rm -f /lib/firmware/morse/bcf_custom.bin
if [[ -n $HALOW_BCF ]]; then
	install -m 0644 "$HALOW_BCF" /lib/firmware/morse/bcf_custom.bin
	ln -sf bcf_custom.bin /lib/firmware/morse/bcf_default.bin
else
	ln -sf bcf_HC01P-V2.bin /lib/firmware/morse/bcf_default.bin
fi

echo "==> Device tree overlay ($pinout pinout)"
install -d /boot/overlay-user
rm -f "/boot/overlay-user/$OVERLAY.dts"
if [[ $boot == armbian && $pinout == hat ]]; then
	install -m 0644 "overlay/$OVERLAY.dtbo" "/boot/overlay-user/$OVERLAY.dtbo"
else
	dts="/boot/overlay-user/$OVERLAY.dts"
	if [[ $boot == armbian ]]; then use_labels; else use_paths "$base_dtb"; fi
	custom_dts > "$dts"
	dtc -q -@ -I dts -O dtb -o "/boot/overlay-user/$OVERLAY.dtbo" "$dts" ||
		die "dtc could not compile $dts"
fi
if [[ $pinout == hat ]]; then
	rm -f "$PINOUT_FILE"
else
	{
		echo "# Custom pinout from a733-halow install.sh, offered as the defaults next time."
		for k in SPI_BUS PIN_SCLK PIN_MOSI PIN_MISO PIN_CS PIN_RESET PIN_WAKE PIN_BUSY PIN_IRQ SPI_MHZ EXT_XTAL BCF; do
			v="HALOW_$k"
			echo "HALOW_$k=${!v}"
		done
	} > "$PINOUT_FILE"
	echo "Overlay source: $dts"
fi
if [[ $boot == extlinux ]]; then
	halow_dtb="$(dirname "$base_dtb")/board-halow.dtb"
	fdtoverlay -i "$base_dtb" -o "$halow_dtb.new" "/boot/overlay-user/$OVERLAY.dtbo" ||
		die "the overlay does not apply to $base_dtb"
	mv "$halow_dtb.new" "$halow_dtb"
	extlinux_add "$(dirname "$base_fdt")/board-halow.dtb"
	echo "Added boot entry '$HALOW_LABEL' to $EXTLINUX as the default. The original entry '$(extlinux_base)' is unchanged."
elif grep -q '^user_overlays=' "$ENV_FILE"; then
	grep -Eq "^user_overlays=.*\b$OVERLAY\b" "$ENV_FILE" ||
		sed -i "s/^user_overlays=\(.*\)/user_overlays=\1 $OVERLAY/; s/^user_overlays= /user_overlays=/" "$ENV_FILE"
else
	echo "user_overlays=$OVERLAY" >> "$ENV_FILE"
fi

echo "==> Userspace tools"
install -m 0755 bin/* /usr/local/bin/
ln -sf morse_cli /usr/local/bin/morsectrl

echo "==> Interface name (halow0)"
install -D -m 0644 etc/systemd/network/10-halow.link /etc/systemd/network/10-halow.link
udevadm control --reload 2>/dev/null || true

echo "==> NetworkManager and example configs"
install -D -m 0644 etc/NetworkManager/conf.d/99-unmanaged-halow.conf /etc/NetworkManager/conf.d/99-unmanaged-halow.conf
systemctl reload NetworkManager 2>/dev/null || true
for f in configs/*.conf; do
	[[ -e /etc/$(basename "$f") ]] || install -m 0600 "$f" /etc/
done

echo "==> Startup service (optional)"
# Before v1.0.2 these files named the interface wlan1. Any other name is left alone.
sed -i 's/^interface=wlan[0-9]*[[:space:]]*$/interface=halow0/' /etc/hostapd_s1g.conf
[[ ! -e /etc/default/halow ]] || sed -i 's/^HALOW_IF=wlan[0-9]*[[:space:]]*$/HALOW_IF=halow0/' /etc/default/halow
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
if [[ $pinout == hat ]]; then
	echo "Installed. Power off, fit the antenna, seat the HAT, boot, then run: sudo ./scripts/verify.sh"
else
	echo "Installed with a custom pinout. Power off, fit the antenna, wire the module, boot, then run: sudo ./scripts/verify.sh"
fi
