#!/bin/bash
# Lists defconfig lines that did not make it into .config. Kconfig drops an
# option silently when it was renamed, removed or lacks a dependency.
# Usage: check-defconfig.sh <defconfig> <output dir>
set -u
def="${1:?usage: $0 <defconfig> <output dir>}"
cfg="${2:?usage: $0 <defconfig> <output dir>}/.config"
for f in "$def" "$cfg"; do [ -f "$f" ] || { echo "missing: $f" >&2; exit 2; }; done

lost=0
while IFS= read -r line; do
	grep -qxF -- "$line" "$cfg" && continue
	# An option that is absent counts as "not set".
	case "$line" in
	"# "*) sym="${line#\# }"; sym="${sym% is not set}"
	       grep -q "^${sym}=" "$cfg" || continue ;;
	esac
	echo "LOST  $line"; lost=$((lost + 1))
done < <(grep -E '^(BR2_|# BR2_.* is not set)' "$def")

[ "$lost" -eq 0 ] && { echo "OK    every option is in .config"; exit 0; }
exit 1
