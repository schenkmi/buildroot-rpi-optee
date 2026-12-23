# U-Boot boot script (compiled to boot.scr by mkimage).
# The kernel is loaded from /boot on the ext4 rootfs (partition 2). The device
# tree is the one the GPU firmware loaded from the FAT partition
# (bcm2837-rpi-3-b-plus.dtb, overlays applied), passed in ${fdt_addr}.

setenv bootargs "console=ttyS1,115200 root=PARTUUID=52503342-02 rootfstype=ext4 rootwait"

load mmc 0:2 ${kernel_addr_r} boot/Image

booti ${kernel_addr_r} - ${fdt_addr}
