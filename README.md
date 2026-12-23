# buildroot-external: Raspberry Pi 3 B+ with TF-A, OP-TEE, U-Boot and Linux 7.x

Buildroot 2026.11 br2-external tree (`RPI3_UBOOT`). The buildroot checkout stays
unmodified.

| Component | Version / source |
|---|---|
| Toolchain | Bootlin pre-built aarch64 glibc, stable (GCC 15.3) |
| Linux | 7.3.x (`BR2_LINUX_KERNEL_LATEST_VERSION`), arm64 defconfig + fragments |
| U-Boot | 2026.10, `rpi_arm64` |
| TF-A | v2.12, platform `rpi3` |
| OP-TEE | 4.9.0, platform `rpi3` |
| Console | mini UART, GPIO14/15, 115200 8N1 (`ttyS1`) |

Two configurations:

| Defconfig | Boot chain |
|---|---|
| `rpi3bp_uboot_defconfig` | GPU firmware -> U-Boot -> Linux (baseline) |
| `rpi3bp_optee_defconfig` | GPU firmware -> TF-A -> OP-TEE -> U-Boot -> Linux |

**Security:** the TF-A `rpi3` port is not a secure system. All DRAM is visible
to both worlds. Use it to develop and test the OP-TEE stack, not to protect
secrets.

## Build

With `buildroot/` and `buildroot-external/` side by side:

```sh
make -C buildroot O=$PWD/buildroot-output-rpi3-optee \
     BR2_EXTERNAL=$PWD/buildroot-external rpi3bp_optee_defconfig
make -C buildroot O=$PWD/buildroot-output-rpi3-optee
```

For the baseline use `rpi3bp_uboot_defconfig` and another output directory.
Write `<output>/images/sdcard.img` to the SD card.

### Build SDK

```sh
cd /work/buildroot-u-boot-rpi
make -C buildroot O=$PWD/buildroot-output-rpi3-optee sdk
```

## Layout

    external.desc / external.mk / Config.in
    configs/rpi3bp_uboot_defconfig
    configs/rpi3bp_optee_defconfig
    board/rpi3bp/config.txt             GPU firmware config, baseline
    board/rpi3bp/boot.cmd               U-Boot script, baseline
    board/rpi3bp/cmdline.txt            informational, U-Boot sets bootargs
    board/rpi3bp/linux.fragment         kernel additions
    board/rpi3bp/genimage.cfg.in        SD image layout (both variants)
    board/rpi3bp/post-image.sh          builds sdcard.img (both variants)
    board/rpi3bp-optee/config.txt       GPU firmware config, TF-A
    board/rpi3bp-optee/boot.cmd         U-Boot script, patches the device tree
    board/rpi3bp-optee/cmdline.txt      informational
    board/rpi3bp-optee/linux-optee.fragment
    patches/                            BR2_GLOBAL_PATCH_DIR (empty)

## How it fits together

### Baseline

- The GPU firmware loads `u-boot.bin` (`kernel=` in `config.txt`).
- The firmware needs a DTB on the FAT partition and passes it to U-Boot.
  `post-image.sh` copies the kernel-built `bcm2837-rpi-3-b-plus.dtb` there.
- `boot.scr` loads `boot/Image` from the ext4 partition.
- Root is `root=PARTUUID=52503342-02`, from the disk signature in
  `genimage.cfg.in`. Keep that, `boot.cmd` and `cmdline.txt` in step.

### TF-A + OP-TEE

`armstub8.bin` holds TF-A BL1 at offset 0 and, at `0x20000`, the FIP with BL2,
BL31, BL32 (OP-TEE) and BL33 (U-Boot). It must not exceed 2 MiB.

| Address | Content |
|---|---|
| `0x00000000` | `armstub8.bin` |
| `0x05600000` | DTB, loaded by the GPU firmware |
| `0x08000000` (4 MiB) | OP-TEE static shared memory |
| `0x10000000` (1 MiB) | TF-A BL2/BL31 |
| `0x10100000` (15 MiB) | OP-TEE |
| `0x11000000` | U-Boot |

- `RPI3_DIRECT_LINUX_BOOT=1` and `RPI3_PRELOADED_DTB_BASE=0x05600000` make BL31
  pass the DTB address to U-Boot in `x0`. The address must equal
  `device_tree_address` in `config.txt`.
- **`dummy-kernel.bin`:** the GPU firmware insists on a "kernel" file and copies
  it to `0x80000`, inside the FIP, even with `kernel_address=0x02000000`. The
  file is therefore a copy of the 4 KiB already at that offset in
  `armstub8.bin`, so the copy changes nothing. `post-image.sh` creates it.
- **`boot.cmd`** copies U-Boot's device tree to `${fdt_addr_r}` and patches the
  copy: PSCI node, `enable-method = "psci"` on all CPUs, `/firmware/optee`, and
  reservations for TF-A and OP-TEE memory.

### Updating a card without reflashing

Copy what changed to the FAT partition:

- `images/boot.scr` after editing `boot.cmd`
  (`make host-uboot-tools-rebuild all`).
- `images/armstub8.bin` after a TF-A, OP-TEE or U-Boot change, **always together
  with** `images/dummy-kernel.bin`.

## Verify on the target

```sh
nproc                      # 4
dmesg | grep -i psci       # PSCIv1.1 detected in firmware
dmesg | grep -i optee      # initialized driver
ls /dev/tee*               # /dev/tee0 /dev/teepriv0
ps | grep tee-supplicant
xtest                      # OP-TEE test suite
```

## Steps taken, and what went wrong

### 1. U-Boot baseline

| Symptom | Cause | Fix |
|---|---|---|
| No console output | No DTB on the FAT partition | `post-image.sh` copies it |
| No kernel messages on the console | `console=ttyS0`; the mini UART is `ttyS1` | Corrected `boot.cmd` |
| Fix had no effect | Old `boot.scr` | `make host-uboot-tools-rebuild all` |

### 2. TF-A, OP-TEE and U-Boot

| Symptom | Cause | Fix |
|---|---|---|
| Silence after BL31; hang at `Initializing BL32` | GPU firmware copied `u-boot.bin` (the placeholder "kernel") over the FIP | Separate placeholder |
| U-Boot crash after the MMC line | A zero-filled placeholder still blanked 4 KiB of U-Boot | Placeholder cut from `armstub8.bin` |
| U-Boot data abort after `Working FDT set to ...` | Script edited U-Boot's live device tree | Patch a copy |
| `optee: api uid mismatch` | Expected while OP-TEE was switched off | Enable BL32 |

The hang at `Initializing BL32` was not analysed on its own; it was gone with
OP-TEE enabled once the fixes above were in.

## Debugging notes

- `uart_2ndstage=1` in `config.txt` shows the GPU firmware's log.
- For more TF-A output add `LOG_LEVEL=50` to
  `BR2_TARGET_ARM_TRUSTED_FIRMWARE_ADDITIONAL_VARIABLES` (default is less).
- If U-Boot is silent, print characters straight to the mini UART data register
  (`0x3f215040`) from its start-up code.
- If U-Boot crashes, `ELR - relocation offset` gives the address to look up in
  the `u-boot` ELF. A RAM word that differs from the same offset in the binary
  means something overwrote memory.

## Open items

- Next stage: FIT signature verification (`CONFIG_FIT_SIGNATURE`). U-Boot takes
  its device tree from the firmware here (`devicetree: board`), so where to put
  the public key has to be designed first.


## Build snippet

### Rebuild U-Boot and TF-A if you change the configuration:

```sh
cd /work/buildroot-rpi-optee
make -C buildroot \
     O=$PWD/buildroot-output-rpi3-optee \
     BR2_EXTERNAL=$PWD/buildroot-external \
     rpi3bp_optee_defconfig
make -C buildroot-output-rpi3-optee uboot-dirclean arm-trusted-firmware-dirclean rpi-firmware-rebuild
make -C buildroot O=$PWD/buildroot-output-rpi3-optee 2>&1 | tee $PWD/buildroot-output-rpi3-optee/build.log 
```

### Clean
```sh
cd /work/buildroot-rpi-optee
make -C buildroot O=$PWD/buildroot-output-rpi3-optee  clean
```

## Git submodule

### Add Buildroot 2026.11 as submodule
```sh
cd /work/buildroot-rpi-optee
git submodule add https://github.com/buildroot/buildroot.git buildroot
cd buildroot
git checkout 2026.11
```

```sh
cd ..
git add .gitmodules external/buildroot
git commit -m "Add Buildroot 2026.11 as submodule"
```

### Update Buildroot submodule to a newer version
```sh
cd /work/buildroot-rpi-optee/buildroot
git fetch origin --tag
git checkout 2026.11
cd ..
git commit -m "Update Buildroot submodule to 2026.11" buildroot
```

## Flash SD card
```sh
cd /work/buildroot-rpi-optee
sudo umount /dev/sdX?*
sudo dd if=buildroot-output-rpi3-optee/images/sdcard.img of=/dev/sdX bs=1M conv=fdatasync status=progress
```

## Change git commit author
```sh
git config user.name "Michael Schenk"
git config user.email "michaelschenk72@gmail.com"
```
```sh
git commit --amend --reset-author --no-edit
```


## Docker

### Build the Docker image
```sh
cd /work/buildroot-rpi-optee
docker build -t buildroot-dev:latest .
```
### Start the development container
```sh
docker run --rm -it \
--name buildroot-dev \
-v "$(pwd):/build" \
buildroot-dev:latest
```
### List all images
```sh
docker image ls
```

### Clean up
```sh
docker stop buildroot-dev
docker rm buildroot-dev
docker rmi buildroot-dev:latest
``` 

## Misc

### Tag a release
```sh
git tag -a V2.1.0 -m "update to buildroot 2026.11, TF v2.12, OP_TEE 4.9.0, U-Boot 2026.10 and Kernel 7.3.x with FIT signature verification"
```
git push --tags
```sh


