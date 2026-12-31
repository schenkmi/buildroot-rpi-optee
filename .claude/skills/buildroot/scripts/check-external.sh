#!/bin/bash
# Static consistency check of a br2-external tree. Reads only.
# Usage: check-external.sh <br2-external dir>
set -u
ext="$(cd "${1:?usage: $0 <br2-external dir>}" && pwd)" || exit 2
bad=0
ok()   { echo "OK    $*"; }
fail() { echo "FAIL  $*"; bad=1; }
note() { echo "NOTE  $*"; }
code() { grep -hv '^[[:space:]]*#' "$@" 2>/dev/null; }

# 1. The three mandatory files and the name.
for f in external.desc external.mk Config.in; do [ -f "$ext/$f" ] || fail "$f is missing"; done
[ -f "$ext/external.desc" ] || exit 1
name="$(sed -n 's/^name:[[:space:]]*//p' "$ext/external.desc")"
case "$name" in ''|*[!A-Za-z0-9_]*) fail "external.desc: name '$name' may only use A-Z a-z 0-9 _"; exit 1 ;; esac
var="BR2_EXTERNAL_${name}_PATH"
ok "external tree $name, variable $var"

# 2. Every use of a tree variable names this tree, and the files exist.
n=0
for d in "$ext"/configs/*_defconfig; do
	[ -f "$d" ] || continue
	n=$((n + 1))
	for f in $(code "$d" | grep -o "\$(${var})/[^ \"]*" | sed "s|\$(${var})|${ext}|" | sort -u); do
		[ -e "$f" ] || fail "${d##*/} names a missing file: ${f#"$ext"/}"
	done
	for v in $(code "$d" | grep -o 'BR2_EXTERNAL_[A-Za-z0-9_]*_PATH' | sort -u); do
		[ "$v" = "$var" ] || note "${d##*/} uses $v, needs another external tree"
	done
	# Scripts must be executable, or the build stops at the very end.
	for s in $(code "$d" | sed -n 's/^BR2_ROOTFS_POST_\(BUILD\|IMAGE\|FAKEROOT\)_SCRIPT="\(.*\)"/\2/p'); do
		s="${s/\$(${var})/$ext}"
		[ ! -f "$s" ] || [ -x "$s" ] || fail "not executable: ${s#"$ext"/}"
	done
	code "$d" | grep -qE '^BR2_TARGET_GENERIC_ROOT_PASSWD="[^$"]+"' && note "${d##*/} holds a plain root password"
done
ok "$n defconfigs read"

# 3. Packages: names match, menu entry is reachable, remote sources have hashes.
menus="$(find "$ext" -name 'Config.in*' -not -path '*/.git/*' -exec cat {} + | grep '^[[:space:]]*source')"
p=0
for mk in "$ext"/package/*/*.mk "$ext"/package/*/*/*.mk; do
	[ -f "$mk" ] || continue
	grep -qE '^\$\(eval \$\((host-)?[a-z-]+-package\)\)' "$mk" || continue
	p=$((p + 1))
	dir="$(dirname "$mk")"; pkg="${dir##*/}"; rel="${dir#"$ext"/}"
	up="$(echo "$pkg" | tr 'a-z.-' 'A-Z__')"
	[ "${mk##*/}" = "$pkg.mk" ] || fail "$rel: ${mk##*/} must be named $pkg.mk"
	grep -qE "^${up}_(VERSION|SITE|SOURCE|DEPENDENCIES|BUILD_CMDS|INSTALL_TARGET_CMDS)|^define ${up}_" "$mk" ||
		fail "$rel: variables must start with ${up}_"
	if grep -qE '^\$\(eval \$\([a-gi-z][a-z-]*-package\)\)' "$mk"; then
		if [ ! -f "$dir/Config.in" ]; then
			fail "$rel: Config.in is missing"
		else
			grep -qE "^(menu)?config BR2_PACKAGE_${up}\$" "$dir/Config.in" ||
				fail "$rel/Config.in does not define BR2_PACKAGE_${up}"
			echo "$menus" | grep -q "/$pkg/Config.in" ||
				fail "$rel/Config.in is not sourced, the package cannot be enabled"
		fi
	fi
	for l in $(grep -oE "BR2_PACKAGE_[A-Z0-9_]+" "$dir/Config.in" 2>/dev/null | sort -u); do
		grep -qE "select $l( |\$)" "$dir/Config.in" || continue
		lib="$(echo "${l#BR2_PACKAGE_}" | tr 'A-Z_' 'a-z.')"
		code "$mk" | grep -qiE "(^|[^a-z])${lib}([^a-z]|\$)" ||
			note "$rel selects $l, but the .mk does not mention it: check ${up}_DEPENDENCIES"
	done
	if ! grep -qE "^${up}_SITE_METHOD *= *local" "$mk" && grep -qE "^${up}_SITE *=" "$mk"; then
		[ -f "$dir/$pkg.hash" ] || fail "$rel: no $pkg.hash for a downloaded source"
	fi
	grep -qE "^${up}_VERSION *= *(master|main|develop|HEAD)\$" "$mk" &&
		fail "$rel: a branch as version is not reproducible"
done
if [ "$p" -gt 0 ]; then
	code "$ext/external.mk" | grep -q 'package/' || fail "external.mk includes no package/*/*.mk"
fi
ok "$p packages read"
exit "$bad"
