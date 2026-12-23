# U-Boot boot script (compiled to boot.scr by mkimage) for TF-A + OP-TEE.
#
# ${fdt_addr} is U-Boot's own control device tree (a relocated copy of the one
# the GPU firmware loaded and TF-A passed on). It knows nothing about TF-A and
# OP-TEE, so it needs patching before booting the kernel. NEVER edit it in
# place: U-Boot's drivers are still using it and U-Boot crashes. Patch a copy
# at ${fdt_addr_r}.

setenv bootargs "console=ttyS1,115200 root=PARTUUID=52503342-02 rootfstype=ext4 rootwait"

fdt move ${fdt_addr} ${fdt_addr_r} 0x20000
fdt resize 8192

# Memory owned by TF-A (secure SRAM, 1 MiB at 0x10000000) and OP-TEE (secure
# DRAM, 15 MiB at 0x10100000). TF-A only reserves the SRAM part in the DTB.
fdt rsvmem add 0x10000000 0x1000000

# OP-TEE's static shared memory (CFG_SHMEM_START/SIZE of its rpi3 port).
fdt rsvmem add 0x08000000 0x400000

# PSCI is provided by TF-A BL31. Use it instead of the spin-table the mainline
# DT describes, otherwise the secondary CPUs never come up.
fdt mknod / psci
fdt set /psci compatible "arm,psci-1.0"
fdt set /psci method "smc"
for n in 0 1 2 3; do
	fdt set /cpus/cpu@${n} enable-method "psci"
	fdt rm /cpus/cpu@${n} cpu-release-addr
done

# OP-TEE (BL32), reached through SMC. /firmware already exists in the Pi DT
# (raspberrypi,bcm2835-firmware), so only the child node is added.
fdt mknod /firmware optee
fdt set /firmware/optee compatible "linaro,optee-tz"
fdt set /firmware/optee method "smc"

load mmc 0:2 ${kernel_addr_r} boot/Image

booti ${kernel_addr_r} - ${fdt_addr_r}
