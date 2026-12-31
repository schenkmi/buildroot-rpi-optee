#!/bin/bash
# Static consistency check of one configuration in a br2-external tree.
# Reads only. Usage: check-tree.sh <br2-external dir> <name>_defconfig
set -u
ext="$(cd "${1:?usage: $0 <br2-external dir> <defconfig name>}" && pwd)" || exit 2
def="$ext/configs/${2:?usage: $0 <br2-external dir> <defconfig name>}"
[ -f "$def" ] || { echo "missing: $def" >&2; exit 2; }

bad=0
ok()   { echo "OK    $*"; }
fail() { echo "FAIL  $*"; bad=1; }
note() { echo "NOTE  $*"; }
code() { grep -v '^[[:space:]]*#' "$@"; }	# without comment lines

name="$(sed -n 's/^name:[[:space:]]*//p' "$ext/external.desc")"
var="BR2_EXTERNAL_${name}_PATH"

# 1. Files named in the defconfig exist.
refs="$(code "$def" | grep -o "\$(${var})/[^ \"]*" | sed "s|\$(${var})|${ext}|" | sort -u)"
miss=0
for f in $refs; do [ -e "$f" ] || { fail "defconfig names a missing file: ${f#"$ext"/}"; miss=1; }; done
[ "$miss" -eq 0 ] && ok "all files named in the defconfig exist"
other="$(code "$def" | grep -o 'BR2_EXTERNAL_[A-Z0-9_]*_PATH' | sort -u | grep -vx "$var")"
[ -z "$other" ] || fail "defconfig uses $other, but external.desc says $name"

# Boards involved: directories of the files above.
dirs="$(for f in $refs; do case "$f" in "$ext"/board/*)
	[ -d "$f" ] && echo "$f" || dirname "$f";; esac; done | sort -u)"

# 2. Raspberry Pi: device tree address and placeholder kernel.
cfgtxt="$(code "$def" | sed -n "s|^BR2_PACKAGE_RPI_FIRMWARE_CONFIG_FILE=\"\$(${var})\(.*\)\"|${ext}\1|p")"
if [ -f "${cfgtxt:-/nonexistent}" ] && code "$cfgtxt" | grep -q '^armstub='; then
	a="$(code "$cfgtxt" | sed -n 's/^device_tree_address=//p')"
	b="$(code "$def" | grep -o 'RPI3_PRELOADED_DTB_BASE=[0-9a-fA-Fx]*' | cut -d= -f2)"
	if [ -n "$a" ] && [ -n "$b" ] && [ $((a)) -eq $((b)) ]; then
		ok "device_tree_address equals RPI3_PRELOADED_DTB_BASE ($a)"
	else
		fail "device_tree_address=${a:-unset}, RPI3_PRELOADED_DTB_BASE=${b:-unset}"
	fi
	k="$(code "$cfgtxt" | sed -n 's/^kernel=//p')"
	case "$k" in
	dummy-kernel.bin) ok "placeholder kernel is dummy-kernel.bin" ;;
	*) fail "kernel=${k:-unset}: the GPU firmware copies this file over the FIP" ;;
	esac
fi

# 3. root=PARTUUID matches the disk signature. A board's own genimage file
#    wins; a board without one uses the shared file.
gen="$(for d in $dirs; do ls "$d"/genimage.cfg* 2>/dev/null; done | sort -u)"
args="$(code "$def" | sed -n 's/^BR2_ROOTFS_POST_SCRIPT_ARGS="\(.*\)"/\1/p' | sed "s|\$(${var})|${ext}|g")"
for w in $args; do
	[ -f "$w" ] && gen="$w"
	[ -d "$w" ] && ls "$w"/genimage.cfg* >/dev/null 2>&1 && gen="$(ls "$w"/genimage.cfg*)"
done
if [ -n "$gen" ]; then
	sig="$(sed -n 's/^[[:space:]]*disk-signature = 0x//p' $gen | tr A-F a-f | sort -u)"
	n=0
	for f in $( { for d in $dirs; do find "$d" -maxdepth 1 -type f \
			\( -name 'boot.cmd' -o -name 'cmdline.txt' -o -name '*.dts' -o -name '*.dtsi' \); done
		printf '%s\n' $refs; } | sort -u); do
		[ -f "$f" ] || continue
		case "$f" in */genimage.cfg*) continue ;; esac
		for p in $(grep -o 'PARTUUID=[0-9a-fA-F]*' "$f" | cut -d= -f2 | tr A-F a-f | sort -u); do
			n=$((n + 1))
			[ "$p" = "$sig" ] || fail "${f#"$ext"/}: PARTUUID=$p, disk signature is ${sig:-unset}"
		done
	done
	[ "$n" -gt 0 ] && [ "$bad" -eq 0 ] && ok "PARTUUID matches the disk signature ($sig)"
fi

# 4. Signed FIT.
if code "$def" | grep -q '_FIT_SIGNING=y'; then
	its="$(for d in $dirs; do ls "$d"/*.its 2>/dev/null; done | head -1)"
	frag="$(for f in $refs; do case "$f" in *.fragment)
		grep -qs '^CONFIG_FIT_SIGNATURE=y' "$f" && echo "$f";; esac; done | head -1)"
	if [ -n "$its" ]; then
		hint="$(sed -n 's/.*key-name-hint = "\(.*\)";/\1/p' "$its" | sort -u)"
		algo="$(sed -n 's/.*algo = "\(.*,.*\)";/\1/p' "$its" | sort -u)"
		cmd="$(tr -d '\\\n' < "$ext/external.mk" | grep -o 'fdt_add_pubkey.*u-boot.dtb')"
		case "$cmd" in *"-n $hint "*) ok "key name '$hint' is the same in the .its and external.mk" ;;
		*) fail "key-name-hint '$hint' is not the -n name in external.mk" ;; esac
		case "$cmd" in *"-a $algo "*) ok "algorithm $algo is the same on both sides" ;;
		*) fail "algorithm '$algo' in the .its differs from -a in external.mk" ;; esac
		case "$cmd" in *"-r conf"*) ok "public key is marked required = conf" ;;
		*) fail "public key is not required: U-Boot would boot unsigned images" ;; esac
		sed -n '/configurations/,$p' "$its" | grep -q 'sign-images = "kernel", "fdt"' &&
			ok "the configuration is signed and covers kernel and fdt" ||
			fail "the configuration signature must cover kernel and fdt"
	else
		fail "FIT signing is on, but no .its file was found"
	fi
	if [ -n "$frag" ]; then
		for l in '# CONFIG_LEGACY_IMAGE_FORMAT is not set' 'CONFIG_ENV_IS_NOWHERE=y' \
			'CONFIG_OF_SEPARATE=y' 'CONFIG_BOOTDELAY=-2' '# CONFIG_CMD_BOOTI is not set' \
			'# CONFIG_BOOTSTD is not set' '# CONFIG_EFI_LOADER is not set' '# CONFIG_CMD_GO is not set'; do
			grep -qxF -- "$l" "$frag" || fail "${frag##*/} lacks: $l"
		done
		ok "U-Boot fragment read: ${frag#"$ext"/}"
	else
		fail "no U-Boot fragment sets CONFIG_FIT_SIGNATURE=y"
	fi
	keys="$(git -C "$ext" ls-files --full-name :/ 2>/dev/null | grep -E '\.key$')"
	[ -z "$keys" ] && ok "no .key file is tracked by git" || fail "private key in git: $keys"
fi

code "$def" | grep -qE 'LATEST_VERSION=y|_LATEST=y' &&
	note "defconfig follows 'latest' versions: a Buildroot update can change them"
exit "$bad"
