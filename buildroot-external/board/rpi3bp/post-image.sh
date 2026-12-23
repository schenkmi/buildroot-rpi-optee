#!/bin/bash
# Post-image script: assembles sdcard.img with genimage.
# $1 = images dir, $2 = board dir (BR2_ROOTFS_POST_SCRIPT_ARGS)

set -e

BOARD_DIR="${2:-$(dirname "$0")}"
GENIMAGE_CFG="${BINARIES_DIR}/genimage.cfg"
GENIMAGE_TMP="${BUILD_DIR}/genimage.tmp"

# Boot partition: GPU firmware files, config.txt, cmdline.txt, U-Boot, boot.scr.
# The GPU firmware looks for bcm2710-rpi-3-b-plus.dtb, bcm2710-rpi-3-b.dtb and
# bcm2837-rpi-3-b-plus.dtb in the boot partition, applies config.txt/overlays
# and hands the result to U-Boot. Without a DTB here U-Boot gets no device tree
# and dies silently, so the mainline kernel DTB (built to ${BINARIES_DIR}) must
# be on the FAT partition. boot.scr passes that same DTB on to the kernel.
FILES=()
for i in "${BINARIES_DIR}"/*.dtb "${BINARIES_DIR}"/rpi-firmware/*; do
	[ -e "${i}" ] || continue
	FILES+=( "${i#${BINARIES_DIR}/}" )
done
FILES+=( "u-boot.bin" )
[ -e "${BINARIES_DIR}/boot.scr" ] && FILES+=( "boot.scr" )
[ -e "${BINARIES_DIR}/fitImage" ] && FILES+=( "fitImage" )

# TF-A variant: BL1 + FIP (BL2, BL31, OP-TEE, U-Boot) in one armstub8.bin.
# The TF-A rpi3 port can only map 2 MiB for BL1 + FIP at the bottom of RAM.
if [ -e "${BINARIES_DIR}/armstub8.bin" ]; then
	ARMSTUB_SIZE=$(stat -c %s "${BINARIES_DIR}/armstub8.bin")
	if [ "${ARMSTUB_SIZE}" -gt $((0x200000)) ]; then
		echo "armstub8.bin is ${ARMSTUB_SIZE} bytes, more than the 2 MiB TF-A rpi3 can load" >&2
		exit 1
	fi
	FILES+=( "armstub8.bin" )
	# Placeholder "kernel" for the GPU firmware. The firmware copies it to
	# 0x80000, which is inside the FIP. armstub8.bin is loaded at address 0,
	# so use the 4 KiB found at file offset 0x80000: the copy then rewrites
	# the bytes that are already there. It must be recreated whenever
	# armstub8.bin changes.
	dd if="${BINARIES_DIR}/armstub8.bin" of="${BINARIES_DIR}/dummy-kernel.bin" \
		bs=4096 skip=$((0x80000 / 4096)) count=1 status=none
	# Zero-pad in case armstub8.bin ends before 0x81000.
	truncate -s 4096 "${BINARIES_DIR}/dummy-kernel.bin"
	FILES+=( "dummy-kernel.bin" )
fi

# Use the board's own genimage template if it has one, else the shared one.
GENIMAGE_IN="${BOARD_DIR}/genimage.cfg.in"
[ -e "${GENIMAGE_IN}" ] || GENIMAGE_IN="$(dirname "$0")/genimage.cfg.in"

BOOT_FILES=$(printf '\\t\\t\\t"%s",\\n' "${FILES[@]}")
sed "s|#BOOT_FILES#|${BOOT_FILES}|" "${GENIMAGE_IN}" > "${GENIMAGE_CFG}"

# genimage copies the given rootpath; hand it an empty one, the rootfs image
# is already built.
trap 'rm -rf "${ROOTPATH_TMP}"' EXIT
ROOTPATH_TMP="$(mktemp -d)"

rm -rf "${GENIMAGE_TMP}"

genimage \
	--rootpath "${ROOTPATH_TMP}"   \
	--tmppath "${GENIMAGE_TMP}"    \
	--inputpath "${BINARIES_DIR}"  \
	--outputpath "${BINARIES_DIR}" \
	--config "${GENIMAGE_CFG}"
