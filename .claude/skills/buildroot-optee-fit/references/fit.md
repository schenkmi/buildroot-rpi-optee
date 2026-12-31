# Signed FIT

## How the pieces connect

1. `gen-key.sh <dir>` makes `fit.key` (private) and `fit.crt`, RSA 2048.
2. A U-Boot post-build hook in `external.mk` adds the public key to U-Boot's
   control device tree with `fdt_add_pubkey ... -n fit -r conf`, then joins
   `u-boot-nodtb.bin` and that tree into `u-boot.bin`.
3. TF-A packs this `u-boot.bin` into the FIP.
4. `fit-image.sh` signs kernel and device tree with `mkimage -k <dir>`, and
   checks the result with `fit_check_sign` against the key taken from U-Boot.
5. U-Boot runs a fixed command: load `fitImage`, `bootm` it, reset on failure.

## Rules, and why

- **The key must be `required = "conf"`** (`-r conf`). Without it U-Boot treats
  the signature as optional and boots foreign images. `fit_check_sign` accepts
  them as well, so a passing check on the good image proves nothing about this.
- **Sign the configuration**, with `sign-images = "kernel", "fdt"`. Signed single
  images could be combined into a pair that never belonged together.
- **The key lives in U-Boot's own tree.** U-Boot must therefore not take its tree
  from a prior stage: `CONFIG_OF_SEPARATE=y`, no `CONFIG_OF_BOARD`. Both boards
  need a small Kconfig patch that drops `OF_HAS_PRIOR_STAGE` with
  `FIT_SIGNATURE`. Check it after each U-Boot update.
- **`key-name-hint` in the `.its` = `-n` name = file name of the key.**
- **Close the other ways to boot:** no legacy images, environment nowhere, no
  preboot, no bootstd, no EFI loader, no `booti` or `go`, `CONFIG_BOOTDELAY=-2`.
  A prompt lets anyone on the serial port boot unsigned code. If `BOOTDELAY=3` is
  set for debugging, tell the user to set it back.
- Kernel arguments belong in the signed device tree (`/chosen/bootargs`).

Needed in the defconfig besides the fragment: `BR2_TARGET_UBOOT_NEEDS_DTC`,
`BR2_TARGET_UBOOT_NEEDS_OPENSSL`, `BR2_PACKAGE_HOST_DTC` and
`BR2_PACKAGE_HOST_UBOOT_TOOLS_FIT_SIGNATURE_SUPPORT`.

## Keys

Keep the private key out of git, logs and chat. Back it up. A new key needs a new
U-Boot, a new firmware image and a newly signed `fitImage`, all installed at once.

## Reading U-Boot's output

| Output | Meaning |
|---|---|
| `sha256,rsa2048:fit+ OK` | signature verified |
| `sha256+ OK` alone | hash only, says nothing about who made the image |
| `fit- error!`, `Failed to verify required signature` | wrong key or changed image |

After the wrong-key message on a good image, compare the U-Boot in the firmware
with the build: `check-images.sh <output>`.
