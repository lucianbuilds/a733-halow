#!/usr/bin/env bash
# Boot entry helpers for images that boot through extlinux.conf (Orange Pi's own
# images). Sourced by install.sh and uninstall.sh.
#
# The HaLow entry is a copy of the image's default entry that loads
# board-halow.dtb. The original entry is never edited, so it stays available in
# the boot menu.
EXTLINUX="${EXTLINUX:-/boot/extlinux/extlinux.conf}"
HALOW_LABEL="halow"
HALOW_MARK="# a733-halow: original default is "

extlinux_default() { awk '$1 == "default" { print $2; exit }' "$EXTLINUX"; }

# The image's own default entry, also when the HaLow entry is already the default.
extlinux_base() {
	local b
	b="$(sed -n "s/^$HALOW_MARK//p" "$EXTLINUX" | head -n1)"
	echo "${b:-$(extlinux_default)}"
}

# extlinux_block LABEL: print one entry, from its "label" line to the next entry
extlinux_block() {
	awk -v l="$1" '$1 == "label" { on = ($2 == l) } /^#/ { on = 0 } on && NF' "$EXTLINUX"
}

# Device tree file used by entry LABEL, as written in extlinux.conf
extlinux_fdt() { extlinux_block "$1" | awk '$1 == "fdt" || $1 == "devicetree" { print $2; exit }'; }

extlinux_replace() { # stdin -> extlinux.conf, in one step
	local tmp="$EXTLINUX.halow-new"
	cat > "$tmp" && [[ -s $tmp ]] || { rm -f "$tmp"; return 1; }
	chmod --reference="$EXTLINUX" "$tmp"
	sync "$tmp"
	mv "$tmp" "$EXTLINUX"
}

# Drop the HaLow entry and make the original entry the default again.
extlinux_remove() {
	local base
	[[ -f $EXTLINUX ]] && grep -q "^$HALOW_MARK" "$EXTLINUX" || return 0
	base="$(extlinux_base)"
	awk -v l="$HALOW_LABEL" -v base="$base" -v mark="$HALOW_MARK" '
		index($0, mark) == 1 { next }
		$1 == "default" { print "default " base; next }
		$1 == "label" { skip = ($2 == l) }
		!skip' "$EXTLINUX" | sed -e :a -e '/^\n*$/{$d;N;ba' -e '}' | extlinux_replace
}

# extlinux_add DTB: add the HaLow entry with this device tree and make it the default
extlinux_add() {
	local base block
	extlinux_remove
	base="$(extlinux_default)"
	block="$(extlinux_block "$base" | awk -v l="$HALOW_LABEL" -v dtb="$1" '
		{ match($0, /^[ \t]*/); ind = substr($0, 1, RLENGTH) }
		$1 == "label" { print "label " l; next }
		$1 == "menu" && $2 == "label" { print $0 " + HaLow"; next }
		$1 == "fdt" || $1 == "devicetree" { print ind $1 " " dtb; next }
		{ print }')"
	{
		awk -v l="$HALOW_LABEL" '$1 == "default" { print "default " l; next } { print }' "$EXTLINUX"
		printf '\n%s%s\n%s\n' "$HALOW_MARK" "$base" "$block"
	} | extlinux_replace
}
