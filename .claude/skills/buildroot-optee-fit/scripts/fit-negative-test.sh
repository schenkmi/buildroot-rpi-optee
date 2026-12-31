#!/bin/bash
# Proves on the host that U-Boot's key rejects a foreign signature, and leaves
# the foreign-signed image for a test on the board. Needs a finished FIT build.
# Usage: fit-negative-test.sh <Buildroot output dir> <result file>
set -eu
out="$(cd "${1:?usage: $0 <Buildroot output dir> <result file>}" && pwd)"
res="$(realpath -m "${2:?usage: $0 <Buildroot output dir> <result file>}")"
case "$res" in "$out"/images/*) echo "refusing to write into images/" >&2; exit 2 ;; esac
key="$(mktemp -d)"; trap 'rm -rf "$key"' EXIT
check() { "$out/host/bin/fit_check_sign" -f "$1" -k "$out/images/u-boot-pubkey.dtb" >/dev/null 2>&1; }

check "$out/images/fitImage" || { echo "FAIL  the good image does not verify, fix that first"; exit 1; }
openssl req -x509 -newkey rsa:2048 -nodes -days 1 -subj "/CN=foreign" \
	-keyout "$key/fit.key" -out "$key/fit.crt" 2>/dev/null
(cd "$out/build/fit" && "$out/host/bin/mkimage" -f image.its -k "$key" "$res" >/dev/null)
if check "$res"; then echo "FAIL  a foreign signature was accepted"; exit 1; fi
echo "OK    foreign signature rejected on the host. Now boot $res:"
echo "      U-Boot must print 'Failed to verify required signature' and reset."
