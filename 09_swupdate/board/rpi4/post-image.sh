#!/bin/bash

set -e

BOARD_DIR="$(dirname $0)"
GENIMAGE_CFG="${BINARIES_DIR}/genimage.cfg"
GENIMAGE_TMP="${BUILD_DIR}/genimage.tmp"

# The RPi-firmware-supplied bcm2711-rpi-4-b.dtb has chosen/stdout-path
# pointing at serial0 (the mini-UART), but dtoverlay=miniuart-bt repurposes
# that for Bluetooth and gives GPIO14/15 to the PL011 (serial1) instead.
# Without this fixup, U-Boot's serial_check_stdout() tries to bind the
# mini-UART node as console and crashes.
mkdir -p "${BINARIES_DIR}/rpi-firmware/overlays"
"${HOST_DIR}/bin/dtc" -@ -I dts -O dtb \
	-o "${BINARIES_DIR}/rpi-firmware/overlays/fix-stdout.dtbo" \
	"${BOARD_DIR}/fix-stdout.dts"

# SWUpdate keeps its update state (ustate) in U-Boot's settings file,
# /boot/uboot.env. U-Boot only creates that file the first time it saves
# its settings, which may never happen, and SWUpdate can't work without
# it. So build a starting copy from U-Boot's defaults here.
"${HOST_DIR}/bin/mkenvimage" -s 0x4000 \
	-o "${BINARIES_DIR}/uboot.env" \
	"${TARGET_DIR}/etc/u-boot-initial-env"

FILES=()
for i in "${BINARIES_DIR}"/*.dtb "${BINARIES_DIR}"/rpi-firmware/*; do
	FILES+=( "${i#${BINARIES_DIR}/}" )
done
FILES+=( "Image" "u-boot.bin" "uboot.env" )

EXTLINUX_DIR="${BINARIES_DIR}/extlinux"
mkdir -p "${EXTLINUX_DIR}"
cp "${BOARD_DIR}/extlinux.conf" "${EXTLINUX_DIR}/extlinux.conf"

BOOT_FILES=$(printf '\\t\\t\\t"%s",\\n' "${FILES[@]}")
sed "s|#BOOT_FILES#|${BOOT_FILES}|" "${BOARD_DIR}/genimage.cfg.in" \
	> "${GENIMAGE_CFG}"

# Pass an empty rootpath. genimage makes a full copy of the given rootpath to
# ${GENIMAGE_TMP}/root so passing TARGET_DIR would be a waste of time and disk
# space. We don't rely on genimage to build the rootfs image, just to insert a
# pre-built one in the disk image.
trap 'rm -rf "${ROOTPATH_TMP}"' EXIT
ROOTPATH_TMP="$(mktemp -d)"

rm -rf "${GENIMAGE_TMP}"

genimage \
	--rootpath "${ROOTPATH_TMP}"   \
	--tmppath "${GENIMAGE_TMP}"    \
	--inputpath "${BINARIES_DIR}"  \
	--outputpath "${BINARIES_DIR}" \
	--config "${GENIMAGE_CFG}"

exit $?
