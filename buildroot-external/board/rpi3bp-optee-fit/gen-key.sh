#!/bin/sh
# Creates the RSA key pair used to sign the FIT image.
# Usage: gen-key.sh <key directory>
set -e
dir="${1:?usage: $0 <key directory>}"
if [ -e "${dir}/fit.key" ]; then
	echo "${dir}/fit.key exists, not overwriting it" >&2
	exit 1
fi
umask 077
mkdir -p "${dir}"
openssl req -x509 -newkey rsa:2048 -nodes -days 3650 -subj "/CN=rpi3 FIT key" \
	-keyout "${dir}/fit.key" -out "${dir}/fit.crt"
echo "Created ${dir}/fit.key (keep private) and ${dir}/fit.crt"
