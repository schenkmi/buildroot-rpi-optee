# From U-Boot to TF-A + OP-TEE on the Raspberry Pi 3 B+

How `rpi3bp_optee_defconfig` was derived from `rpi3bp_uboot_defconfig`, what
failed on the way, how each cause was found, and what to check after an update.
Work done 20 to 23 December 2026 with Buildroot 2026.11.

## Contents

1. [Starting point](#1-starting-point)
2. [End result](#2-end-result)
3. [What was added for TF-A and OP-TEE](#3-what-was-added-for-tf-a-and-op-tee)
4. [Bring-up, step by step](#4-bring-up-step-by-step)
5. [Dead ends](#5-dead-ends)
6. [Updating later](#6-updating-later)
7. [Debugging toolbox](#7-debugging-toolbox)
8. [Status and open items](#8-status-and-open-items)

## 1. Starting point

The U-Boot-only variant booted to a login prompt:

    GPU firmware -> u-boot.bin -> boot.scr -> Linux

| Item | Value |
|---|---|
| Defconfig | `rpi3bp_uboot_defconfig` |
| U-Boot | `rpi_arm64`, loaded by the GPU firmware |
| Device tree | `bcm2837-rpi-3-b-plus.dtb` on the FAT partition, passed on by the firmware |
| Console | mini UART `ttyS1`, 115200 8N1 |

Three problems had to be solved to get there. They still apply to both variants:

- Without a DTB on the FAT partition, U-Boot prints nothing.
- On the mainline device tree the mini UART is `ttyS1`, not `ttyS0`.
- Editing `boot.cmd` does not regenerate `boot.scr`. Run
  `make host-uboot-tools-rebuild all`.

Keep this variant working. It is the reference when the TF-A variant fails.

## 2. End result

    GPU firmware -> armstub8.bin
                      BL1 -> BL2 -> BL31 -> BL32 (OP-TEE)
                                         -> BL33 (U-Boot) -> boot.scr -> Linux

| Address | Content |
|---|---|
| `0x00000000` | BL1 (start of `armstub8.bin`) |
| `0x00020000` | FIP: BL2, BL31, BL32, BL33 |
| `0x05600000` | device tree, loaded by the GPU firmware |
| `0x08000000`, 4 MiB | OP-TEE static shared memory |
| `0x10000000`, 1 MiB | TF-A secure SRAM (BL2, BL31) |
| `0x10100000`, 15 MiB | OP-TEE |
| `0x11000000` | U-Boot |

BL1 plus FIP must stay within 2 MiB.

## 3. What was added for TF-A and OP-TEE

The baseline files were left alone, except `post-image.sh`, which both variants
share.

### 3.1 `configs/rpi3bp_optee_defconfig`

A copy of the baseline defconfig with these changes:

```make
# TF-A
BR2_TARGET_ARM_TRUSTED_FIRMWARE=y
BR2_TARGET_ARM_TRUSTED_FIRMWARE_PLATFORM="rpi3"
BR2_TARGET_ARM_TRUSTED_FIRMWARE_FIP=y
BR2_TARGET_ARM_TRUSTED_FIRMWARE_BL32_OPTEE=y
BR2_TARGET_ARM_TRUSTED_FIRMWARE_UBOOT_AS_BL33=y
BR2_TARGET_ARM_TRUSTED_FIRMWARE_ADDITIONAL_VARIABLES="RPI3_DIRECT_LINUX_BOOT=1 RPI3_PRELOADED_DTB_BASE=0x05600000"
BR2_TARGET_ARM_TRUSTED_FIRMWARE_IMAGES="armstub8.bin"

# OP-TEE OS and Linux userspace
BR2_TARGET_OPTEE_OS=y
BR2_TARGET_OPTEE_OS_PLATFORM="rpi3"
BR2_PACKAGE_OPTEE_CLIENT=y
BR2_PACKAGE_OPTEE_TEST=y
```

It also points to the `board/rpi3bp-optee/` files (`config.txt`, `cmdline.txt`,
`boot.cmd`), adds `linux-optee.fragment` and passes that directory to
`post-image.sh`.

`RPI3_DIRECT_LINUX_BOOT=1` is needed although Linux is not booted directly: it
makes BL31 pass the device tree address in `x0`, where U-Boot's Raspberry Pi
code expects it.

No U-Boot change was needed. `rpi_arm64` is position independent, so it runs at
`0x11000000` without setting a text base.

### 3.2 `board/rpi3bp-optee/config.txt`

| Line | Purpose |
|---|---|
| `armstub=armstub8.bin` | run TF-A instead of the firmware's own stub |
| `kernel=dummy-kernel.bin` | placeholder, see step 7 |
| `kernel_address=0x02000000` | kept, although the firmware still copied the file to `0x80000` |
| `device_tree_address=0x05600000` | must equal `RPI3_PRELOADED_DTB_BASE` |
| `enable_uart=1` | mini UART on GPIO14/15 |

### 3.3 `board/rpi3bp-optee/boot.cmd`

The mainline device tree knows nothing about TF-A or OP-TEE, so the script:

1. copies U-Boot's tree to `${fdt_addr_r}` and works on the copy,
2. reserves the TF-A/OP-TEE memory and the shared memory,
3. adds a `/psci` node with method `smc`,
4. sets `enable-method = "psci"` on the four CPUs and removes `cpu-release-addr`,
5. adds `/firmware/optee`,
6. loads `Image` and boots it with the patched copy.

### 3.4 Other files

- `linux-optee.fragment`: `CONFIG_ARM_PSCI_FW`, `CONFIG_TEE`, `CONFIG_OPTEE`.
- `post-image.sh`: checks the 2 MiB limit, adds `armstub8.bin` to the FAT
  partition and creates `dummy-kernel.bin`.

## 4. Bring-up, step by step

Each step shows what was seen, what it meant and what changed. Fixes marked
"temporary" are not in the final tree.

### Step 1: first boot, silent after BL31

**Seen:** BL1, BL2 and `BL31: Built`, then nothing.

**Meaning:** with the default `RPI3_RUNTIME_UART=-1`, BL31 stops printing after
its own start-up. The silence alone therefore says nothing about OP-TEE or
U-Boot.

**Change (temporary):** add `RPI3_RUNTIME_UART=1 LOG_LEVEL=40` to the TF-A
variables.

`ERROR: rpi3: Unknown board revision 0x00a020d4` is harmless. TF-A v2.12 only
uses the revision to print a model name and does not know this one.

### Step 2: hang at `BL31: Initializing BL32`

**Change (temporary):** switch off
`BR2_TARGET_ARM_TRUSTED_FIRMWARE_BL32_OPTEE`, keeping `BR2_TARGET_OPTEE_OS=y`,
to test the chain without OP-TEE.

**Seen:** BL31 reached `SPSR = 0x3c9` (exit to EL2), U-Boot printed nothing,
also not on HDMI.

### Step 3: is the device tree pointer correct?

**Change (temporary):** `LOG_LEVEL=50`, which prints BL31's register arguments.

**Seen:** `Argument #0 = 0x5600000`. The pointer was correct.

### Step 4: does TF-A reach BL33 at all?

**Change (temporary):** replace U-Boot with a 112-byte stub through
`BR2_TARGET_ARM_TRUSTED_FIRMWARE_UBOOT_BL33_IMAGE`.

**Seen:** `BL33 stub reached, EL2`. The handoff worked, so the fault was in or
under U-Boot.

### Step 5: how far does U-Boot get?

**Change (temporary):** a U-Boot patch writing straight to the mini UART data
register (`0x3f215040`): letters from the start-up assembly, then the name of
each init function, and a register dump in the exception vectors.

**Seen:** first `ABC`, then a fault dump:
`ESR`, `ELR` (failing instruction), `FAR` (accessed address) and more.

### Step 6: the code in RAM differs from the file

**Method:** subtract the load address `0x11000000` from `ELR`, then compare the
instruction in RAM with the same offset in the binary.

```sh
host/bin/aarch64-linux-addr2line -f -e build/uboot-*/u-boot <offset>
xxd -s <offset> -l 4 images/u-boot.bin
```

**Seen:** the word in RAM was not the word in the file, but it did occur in the
file at another offset, `0x50cf4` lower. `armstub8.bin` itself matched
`u-boot.bin`.

**Cause:** `config.txt` named `u-boot.bin` as the `kernel=` placeholder. The GPU
firmware copied it to `0x80000`, on top of the FIP, before TF-A read the FIP.

### Step 7: fixing the placeholder, two attempts

| Attempt | Result |
|---|---|
| 4 KiB of zeros | U-Boot ran much further, then crashed inside the zeroed range. |
| 4 KiB copied from offset `0x80000` of `armstub8.bin` | Works. The firmware rewrites the bytes already there. |

```sh
dd if=armstub8.bin of=dummy-kernel.bin bs=4096 skip=128 count=1
```

`128 * 4096 = 0x80000`. **The two files belong together.** Recreate the
placeholder whenever `armstub8.bin` changes.

### Step 8: crash after `Working FDT set to ...`

**Cause:** `boot.cmd` edited `${fdt_addr}`, which is U-Boot's live device tree.

**Fix:** `fdt move ${fdt_addr} ${fdt_addr_r} 0x20000`, patch the copy, and pass
`${fdt_addr_r}` to `booti`.

The first retry crashed identically because the card still had the old
`boot.scr`. The address printed after `Working FDT set to` shows which script
ran: `5600000` is the new one.

### Step 9: Linux boots, OP-TEE still off

**Seen:** PSCIv1.1 detected, four CPUs, `optee: api uid mismatch`. The last
message is expected: the tree declares OP-TEE, but it was not loaded.

### Step 10: OP-TEE on again

**Change:** enable `BL32_OPTEE`, reserve `0x08000000` (4 MiB) in `boot.cmd`,
then rebuild from clean:

```sh
make arm-trusted-firmware-dirclean host-uboot-tools-rebuild all
```

**Seen:** reported working on the board.

The hang from step 2 did not come back. The overwrite is its likely cause, but
this was not tested on its own.

## 5. Dead ends

Recorded so they are not tried again. None of these explained the failures.

| Idea | Why not |
|---|---|
| `CFG_DT=y` for OP-TEE | The `rpi3` TF-A port passes OP-TEE no device tree. |
| `CONFIG_SYS_TEXT_BASE=0x11000000` | The symbol no longer exists; U-Boot is position independent. |
| `CONFIG_SYS_BOOTM_LEN=SZ_32M` | Would lower the arm64 limit; the kernel is about 42 MB. |
| Wrong device tree pointer in `x0` | Disproved in step 3. |
| Stale `u-boot` ELF used for `addr2line` | Disproved by the file times. |

## 6. Updating later

The defconfigs do not pin versions of TF-A, OP-TEE, U-Boot or the kernel. A
Buildroot upgrade can change all four at once. To upgrade safely, consider
pinning them first and changing one at a time.

| After updating | Check | Where |
|---|---|---|
| Buildroot | defconfigs still load without dropping options (`savedefconfig` and compare) | `configs/` |
| GPU firmware | where `kernel=` is copied (`uart_2ndstage=1`) | `config.txt`, `post-image.sh` |
| TF-A | FIP base, BL33 address, secure memory ranges, 2 MiB limit | `docs/plat/rpi3.rst`, `platform_def.h` |
| OP-TEE | `CFG_TZDRAM_*` and `CFG_SHMEM_*` still match the reservations | `core/arch/arm/plat-rpi3/conf.mk`, `boot.cmd` |
| U-Boot | `fdt_addr` still means the control tree; device tree still taken from `x0` | `board/raspberrypi/rpi/rpi.c` |
| Kernel | node paths `/cpus/cpu@0..3`, `/firmware`; DTB file name | `boot.cmd`, defconfig |

Then test in this order:

1. Baseline defconfig boots.
2. TF-A variant with BL32 off boots.
3. TF-A variant with OP-TEE boots.
4. Checks on the target:

```sh
nproc                      # 4
dmesg | grep -i psci
dmesg | grep -i optee
ls /dev/tee*
ps | grep tee-supplicant
xtest
```

## 7. Debugging toolbox

| Tool | Use |
|---|---|
| `uart_2ndstage=1` in `config.txt` | GPU firmware log: which files are loaded, and where |
| `LOG_LEVEL=50 RPI3_RUNTIME_UART=1` | full TF-A log including BL31 |
| BL32 off | separates OP-TEE problems from the rest |
| `earlycon` in bootargs | kernel output before the console driver is up |
| `strings boot.scr` | shows which script is really on the card |
| direct writes to `0x3f215040` | output when U-Boot has no console |
| RAM word against file offset | detects memory being overwritten |

The early U-Boot trace patch was removed from the tree after bring-up. It was
written for U-Boot 2026.10.

## 8. Status and open items

- The board ran TF-A, OP-TEE, U-Boot and Linux 7.3.7. Full `xtest` results were
  not reviewed.
- The cleaned tree (trace patch removed) has not been rebuilt from an empty
  output directory as far as this record goes.
- HDMI output and Ethernet under Linux have not been checked in the TF-A variant.
- **The TF-A `rpi3` port is not a secure system.** All DRAM is visible to both
  worlds.
- Next stage: FIT signature verification. U-Boot takes its device tree from the
  firmware (`devicetree: board`), so where to keep the public key has to be
  designed first.
