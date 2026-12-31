# Raspberry Pi 3 B+

    GPU firmware -> armstub8.bin: BL1 -> BL2 -> BL31 -> BL32 (OP-TEE)
                                                     -> BL33 (U-Boot) -> Linux

Seen working: Buildroot 2026.11, TF-A v2.12 `rpi3`, OP-TEE 4.9.0 `rpi3`, U-Boot
2026.10 `rpi_arm64`, Linux 7.3.x. Console: mini UART, GPIO14/15, 115200 8N1.

## Memory map

| Address | Content | Defined in |
|---|---|---|
| `0x00000000` | `armstub8.bin`: BL1, FIP at `0x20000`; 2 MiB at most | TF-A |
| `0x00200000` | kernel (FIT variant) | `image.its` |
| `0x05600000` | device tree from the GPU firmware | `config.txt` and defconfig |
| `0x08000000`, 4 MiB | OP-TEE shared memory | `CFG_SHMEM_*` |
| `0x10000000`, 1 MiB | TF-A BL2, BL31 | TF-A |
| `0x10100000`, 15 MiB | OP-TEE | `CFG_TZDRAM_*` |
| `0x11000000` | U-Boot | TF-A |
| `0x20000000` | `fitImage` while loading | U-Boot fragment |

## Values that must agree

- `device_tree_address` in `config.txt` = `RPI3_PRELOADED_DTB_BASE` in the
  defconfig.
- OP-TEE's `CFG_*` ranges = reservations in `boot.cmd`, or in `fit-image.sh`
  (`/memreserve/`) for the FIT variant.
- `disk-signature` in `genimage.cfg.in` = `PARTUUID` in `boot.cmd`,
  `cmdline.txt` and `dt-fixups.dtsi`.

## Traps

- **`kernel=` must name `dummy-kernel.bin`.** The GPU firmware copies that file
  to `0x80000`, inside the FIP, even with `kernel_address` set. Any other file
  destroys OP-TEE or U-Boot in RAM. The dummy is the 4 KiB found at that offset
  in `armstub8.bin`, so the copy changes nothing. The two files belong together:
  **always copy both to the card.**
- **`RPI3_DIRECT_LINUX_BOOT=1` is needed although U-Boot is BL33.** It makes BL31
  pass the device tree address in `x0`, where U-Boot looks for it.
- **A DTB must be on the FAT partition.** Without one, U-Boot prints nothing.
- **The console is `ttyS1`**, not `ttyS0`, with the mainline device tree.
- **Never edit `${fdt_addr}` in `boot.cmd`.** It is the tree U-Boot runs on, and
  U-Boot crashes. Run `fdt move ${fdt_addr} ${fdt_addr_r} 0x20000` and
  `fdt resize 8192`, patch the copy, and boot with it.
- The mainline tree knows neither TF-A nor OP-TEE. Add a `/psci` node with method
  `smc`, `enable-method = "psci"` on each CPU without `cpu-release-addr`,
  `/firmware/optee`, and the two memory reservations.
- `Unknown board revision 0x00a020d4` from TF-A is harmless.
- In the FIT variant Linux does not get the firmware's tree, so `dtoverlay=` and
  `dtparam=` have no effect on it. Change `dt-fixups.dtsi`.

## Updating a card

| Changed | Copy to the FAT partition |
|---|---|
| `boot.cmd` | `boot.scr` |
| TF-A, OP-TEE or U-Boot | `armstub8.bin` and `dummy-kernel.bin` |
| Kernel, device tree (FIT) | `fitImage` |
| FIT key | `armstub8.bin`, `dummy-kernel.bin` and `fitImage` |

Without FIT, the kernel is `/boot/Image` on the ext4 partition.
For a whole card, let the user confirm the device from `lsblk` before `dd`.

## Security

Development only. All DRAM is visible to both worlds, and whoever can write the
card can replace `armstub8.bin` together with the public key.
