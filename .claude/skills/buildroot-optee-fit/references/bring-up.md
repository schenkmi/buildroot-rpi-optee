# Bring-up and debugging

## Find the last stage that ran

| Last sign of life | Look at |
|---|---|
| Nothing at all | UART, firmware file names, FAT partition; on the Pi `uart_2ndstage=1` |
| `BL31: Built`, then silence | On the Pi, BL31 stops printing by default: set `RPI3_RUNTIME_UART=1 LOG_LEVEL=40`. The silence alone says nothing |
| `Initializing BL32` | OP-TEE: platform, console, or overwritten memory |
| `Preparing for EL3 exit`, no U-Boot | device tree pointer, U-Boot console, overwritten FIP |
| U-Boot data abort after `Working FDT set to` | script edits U-Boot's live tree |
| `Starting kernel`, then silence | `console=`; add `earlycon`; load address overlap |
| One CPU only | PSCI node or `enable-method` missing |
| `optee: api uid mismatch` | tree declares OP-TEE, but it is not loaded |
| No `/dev/tee0` | `CONFIG_TEE`, `CONFIG_OPTEE`, `/firmware/optee` node |
| Waits for root | `PARTUUID` against the disk signature |

## Split the chain

Change one thing per boot and say beforehand what each result would mean.

1. Boot the previous variant. If it fails too, the cause is not in the new stage.
2. Switch off `BR2_TARGET_ARM_TRUSTED_FIRMWARE_BL32_OPTEE`, keep OP-TEE built.
   This separates OP-TEE from the rest.
3. `LOG_LEVEL=50` in the TF-A variables prints BL31's arguments. On the Pi,
   `Argument #0` must be the device tree address.
4. Replace BL33 with a stub that writes one character to the UART
   (`BR2_TARGET_ARM_TRUSTED_FIRMWARE_UBOOT_BL33_IMAGE`). If it prints, the
   handoff works and U-Boot is at fault.
5. Write characters straight to the UART data register from U-Boot's start code.
   Pi mini UART: `0x3f215040`; QEMU: `0x09000000`.

## Crash addresses

```sh
$O/host/bin/aarch64-linux-addr2line -f -e $O/build/uboot-*/u-boot <offset>
xxd -s <offset> -l 4 $O/images/u-boot.bin
```

`<offset>` is `ELR` minus the load address, or minus the relocation offset once
U-Boot has relocated. **If the word in RAM differs from the file, something
overwrote memory.** Look for what loads there, not for a bug at that line.

## Is the new version really running?

`strings boot.scr` shows the script on the card. The build times that TF-A,
OP-TEE and U-Boot print show the firmware. `check-images.sh` shows whether the
image is current; compare checksums to see whether the card is.

## Adding a board

1. Look for a Buildroot defconfig of the board or SoC, and read the platform docs
   of TF-A (`docs/plat/`), OP-TEE (`core/arch/arm/plat-*/conf.mk`) and U-Boot
   (`doc/board/`). If TF-A or OP-TEE has no port, say so and stop there.
2. Collect before writing anything: who loads the first image, where BL31, BL32
   and BL33 go, OP-TEE's `CFG_TZDRAM_*` and `CFG_SHMEM_*`, the UART, and where
   U-Boot gets its device tree. Put it into a memory map and check for overlaps,
   also with the unpacked kernel.
3. Build the three variants in order and boot each one on the board.
4. Write the memory map and each surprise into the board's README.

Stay within the platform's boot order. On some SoCs U-Boot packs TF-A and OP-TEE,
not the other way round; the rebuild order is then reversed. 32-bit SoCs such as
Cortex-A9 differ further. The two boards here are no template for that.

## Updating Buildroot

The defconfigs may follow "latest" versions, so one update can change TF-A,
OP-TEE, U-Boot and kernel together. Consider pinning them first and changing one
at a time. Then: `check-defconfig.sh`, U-Boot patches still apply, OP-TEE ranges
unchanged, node paths used in `boot.cmd` or `dt-fixups.dtsi` still exist, and
boot all variants in order.
