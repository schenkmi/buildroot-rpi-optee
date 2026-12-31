#!/bin/bash
# Checks that the firmware image holds the current U-Boot and OP-TEE and that
# fitImage verifies against the key in that U-Boot. Reads only.
# Usage: check-images.sh <Buildroot output dir>
set -u
out="${1:?usage: $0 <Buildroot output dir>}"
img="$out/images"; host="$out/host/bin"
[ -d "$img" ] || { echo "missing: $img" >&2; exit 2; }

bad=0
ok()   { echo "OK    $*"; }
fail() { echo "FAIL  $*"; bad=1; }
size() { stat -c %s "$1"; }
u64()  { od -An -tu8 -j "$2" -N 8 "$1" | tr -d ' '; }

fw=
for f in armstub8.bin qemu_fw.bios fip.bin; do [ -f "$img/$f" ] && { fw="$img/$f"; break; }; done
if [ -z "$fw" ]; then
	echo "NOTE  no TF-A image in $img, firmware checks skipped"
else
	# FIP header: magic, serial, flags. Then 40-byte entries: UUID, offset, size, flags.
	fip="$(LC_ALL=C grep -obUaP '\x01\x00\x64\xaa\x78\x56\x34\x12' "$fw" | head -1 | cut -d: -f1)"
	if [ -z "$fip" ]; then
		fail "${fw##*/} holds no FIP"
	else
		in_fip() {	# is file $1 byte for byte one of the FIP entries?
			local e=$((fip + 16)) o s
			while o="$(u64 "$fw" $((e + 16)))"; s="$(u64 "$fw" $((e + 24)))"; [ "${s:-0}" -gt 0 ]; do
				[ "$s" -eq "$(size "$1")" ] &&
					tail -c +$((fip + o + 1)) "$fw" | head -c "$s" | cmp -s - "$1" && return 0
				e=$((e + 40))
			done
			return 1
		}
		for f in u-boot.bin tee-pager_v2.bin; do
			[ -f "$img/$f" ] || continue
			in_fip "$img/$f" && ok "${fw##*/} holds the current $f" ||
				fail "${fw##*/} holds another $f, run: make arm-trusted-firmware-dirclean all"
		done
	fi
fi

if [ -f "$img/armstub8.bin" ]; then
	s="$(size "$img/armstub8.bin")"
	[ "$s" -le $((0x200000)) ] && ok "armstub8.bin is $s bytes, limit 2097152" ||
		fail "armstub8.bin is $s bytes, more than the 2 MiB of the TF-A rpi3 port"
	if [ -f "$img/dummy-kernel.bin" ]; then
		dd if="$img/armstub8.bin" bs=4096 skip=128 count=1 status=none |
			cmp -s -n "$(( s >= 0x81000 ? 4096 : (s > 0x80000 ? s - 0x80000 : 0) ))" - "$img/dummy-kernel.bin" &&
			ok "dummy-kernel.bin matches armstub8.bin" ||
			fail "dummy-kernel.bin does not belong to this armstub8.bin, run: make"
	else
		fail "dummy-kernel.bin is missing"
	fi
fi

if [ -f "$img/u-boot-pubkey.dtb" ]; then
	k="$img/u-boot-pubkey.dtb"
	tail -c "$(size "$k")" "$img/u-boot.bin" | cmp -s - "$k" &&
		ok "u-boot.bin carries u-boot-pubkey.dtb" ||
		fail "u-boot.bin does not end with u-boot-pubkey.dtb, run: make uboot-dirclean arm-trusted-firmware-dirclean all"
	# Without "required", fit_check_sign and U-Boot accept foreign signatures.
	get="$host/fdtget"; [ -x "$get" ] || get=fdtget
	if command -v "$get" >/dev/null; then
		req="$(for n in $("$get" -l "$k" /signature 2>/dev/null); do
			"$get" "$k" "/signature/$n" required 2>/dev/null; done | sort -u)"
		[ "$req" = conf ] && ok "the public key is required = conf" ||
			fail "public key is required = ${req:-unset}, must be conf: foreign images would boot"
	else
		fail "no fdtget, cannot check that the key is required (BR2_PACKAGE_HOST_DTC=y)"
	fi
	if [ ! -f "$img/fitImage" ]; then
		fail "fitImage is missing"
	elif "$host/fit_check_sign" -f "$img/fitImage" -k "$k" >/dev/null 2>&1; then
		ok "fitImage verifies against U-Boot's key"
	else
		fail "fitImage does not verify against U-Boot's key"
	fi
fi
exit "$bad"
