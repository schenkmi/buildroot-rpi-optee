# TF-A + OP-TEE + U-Boot with a signed FIT image

`rpi3bp_optee_fit_defconfig` is `rpi3bp_optee_defconfig` with verified boot of
the kernel and device tree.

## Build

```sh
cd /work/buildroot-rpi-optee
# once: create the signing key in ./keys (ignored by git)
buildroot-external/board/rpi3bp-optee-fit/gen-key.sh keys

make -C buildroot O=$PWD/buildroot-output-rpi3-optee-fit \
     BR2_EXTERNAL=$PWD/buildroot-external rpi3bp_optee_fit_defconfig
make -C buildroot O=$PWD/buildroot-output-rpi3-optee-fit
```

`gen-key.sh` needs the `openssl` command. Another key directory can be set with
`BR2_RPI3_FIT_KEY_DIR`.

## How it works

1. U-Boot is built with its own device tree (`devicetree: separate`) instead of
   the one from the GPU firmware. The patch in `uboot-patches/` permits this.
2. After the U-Boot build, `external.mk` adds the public key to that tree, marked
   `required = "conf"`, and reassembles `u-boot.bin`. TF-A packs it into the FIP.
3. `fit-image.sh` adds the PSCI, OP-TEE and memory reservation entries to the
   kernel DTB, puts `bootargs` into `/chosen`, and signs kernel and DTB into
   `fitImage`. It checks the result against U-Boot's key.
4. U-Boot runs a fixed boot command: load `fitImage` from the FAT partition and
   `bootm` it. On failure it resets. It ignores `uboot.env` and `boot.scr` and
   gives no shell.

## What is protected, and what is not

Protected: a changed or foreign-signed kernel, device tree or kernel command
line does not boot through this U-Boot.

Not protected:

- `armstub8.bin`, which holds U-Boot and the public key, and `config.txt` on the
  SD card. The Pi 3 B+ setup here has no hardware root of trust, so whoever can
  write the card can replace them.
- The root file system. It is not verified.
- Secrets in RAM. The TF-A `rpi3` port does not isolate the secure world.

## Changes compared with the OP-TEE variant

- Linux no longer gets the firmware's device tree, so `dtoverlay=` and
  `dtparam=` in `config.txt` have no effect on Linux.
- Kernel arguments are set in `dt-fixups.dtsi`, not in a boot script.
- The kernel is in `fitImage` on the FAT partition (64 MiB), not in `/boot`.

## Updating

| Changed | Run | Copy to the FAT partition |
|---|---|---|
| Kernel or `dt-fixups.dtsi` | `make` (`make linux-rebuild all` for kernel config) | `fitImage` |
| U-Boot settings or key | `make uboot-dirclean arm-trusted-firmware-dirclean all` | `armstub8.bin`, `dummy-kernel.bin`, `fitImage` |

## Verify on the board

A good boot shows `sha256,rsa2048:fit+ OK` before `Starting kernel`. Then run
the checks from the OP-TEE variant (`nproc`, `dmesg | grep -i optee`, `xtest`).

Negative test: create a second key pair and sign a copy of the image with it,
for example:

```sh
cd buildroot-output-rpi3-optee-fit
gen=../buildroot-external/board/rpi3bp-optee-fit/gen-key.sh
$gen /tmp/otherkey
cd build/fit && ../../host/bin/mkimage -f image.its -k /tmp/otherkey /tmp/fitImage.bad
```

Copy `/tmp/fitImage.bad` to the card as `fitImage`. U-Boot must report
`Failed to verify required signature` and reset. Then copy the good file back.

## Debugging

For a U-Boot prompt during development, set `CONFIG_BOOTDELAY=3` in
`uboot-fit.fragment`. **A prompt lets anyone on the serial port boot unsigned
code**, so set it back to `-2` afterwards.
