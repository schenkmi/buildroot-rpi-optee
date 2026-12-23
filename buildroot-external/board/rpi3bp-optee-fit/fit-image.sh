#!/bin/bash
# Builds and signs ${BINARIES_DIR}/fitImage. Runs before post-image.sh.
# $1 = images dir, $2 = board dir (BR2_ROOTFS_POST_SCRIPT_ARGS)
# RPI3_FIT_KEY_DIR is exported by external.mk.

set -e -o pipefail

BOARD_DIR="$2"
DTB="${BINARIES_DIR}/bcm2837-rpi-3-b-plus.dtb"
WORK="${BUILD_DIR}/fit"

die() {
	echo "fit-image.sh: $*" >&2
	exit 1
}

# Never leave an older fitImage behind if anything below fails.
rm -f "${BINARIES_DIR}/fitImage"

[ -f "${RPI3_FIT_KEY_DIR}/fit.key" ] || die "no private key ${RPI3_FIT_KEY_DIR}/fit.key"
[ -f "${BINARIES_DIR}/u-boot-pubkey.dtb" ] || die "U-Boot was built without the key, run: make uboot-rebuild"

# A U-Boot that changed (new key) must also be the one packed into the FIP,
# where BL33 is the last image.
tail -c "$(stat -c %s "${BINARIES_DIR}/u-boot.bin")" "${BINARIES_DIR}/armstub8.bin" |
	cmp -s - "${BINARIES_DIR}/u-boot.bin" ||
	die "armstub8.bin holds an older U-Boot, run: make arm-trusted-firmware-dirclean all"

rm -rf "${WORK}"
mkdir -p "${WORK}"

# Kernel DTB plus the TF-A/OP-TEE changes. /memreserve/ has to precede the
# root node: TF-A + OP-TEE memory, then OP-TEE's shared memory.
dtc -q -I dtb -O dts "${DTB}" |
	sed 's|^/dts-v1/;|&\n/memreserve/ 0x10000000 0x1000000;\n/memreserve/ 0x08000000 0x400000;|' \
		> "${WORK}/kernel.dts"
cat "${BOARD_DIR}/dt-fixups.dtsi" >> "${WORK}/kernel.dts"
dtc -q -I dts -O dtb -o "${WORK}/kernel.dtb" "${WORK}/kernel.dts"

gzip -9 -n -c "${BINARIES_DIR}/Image" > "${WORK}/Image.gz"
cp "${BOARD_DIR}/image.its" "${WORK}/image.its"

"${HOST_DIR}/bin/mkimage" -f "${WORK}/image.its" -k "${RPI3_FIT_KEY_DIR}" \
	"${WORK}/fitImage" > "${WORK}/mkimage.log" || die "signing failed, see ${WORK}/mkimage.log"

# Check the signature against the very key U-Boot carries.
"${HOST_DIR}/bin/fit_check_sign" -f "${WORK}/fitImage" \
	-k "${BINARIES_DIR}/u-boot-pubkey.dtb" > "${WORK}/check.log" 2>&1 ||
	die "signature does not match U-Boot's public key, see ${WORK}/check.log"

cp "${WORK}/fitImage" "${BINARIES_DIR}/fitImage"
