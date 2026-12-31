---
name: buildroot-optee-fit
description: Build, change, port and debug Buildroot systems with TF-A, OP-TEE, U-Boot and a signed FIT image, kept in a br2-external tree. Use for any work on br2-external defconfigs, FIP or armstub8.bin, BL31/BL32/BL33, OP-TEE or xtest, trusted applications (TA), fitImage, mkimage or image.its, U-Boot verified boot, boot.cmd, or a board that hangs or goes silent between firmware and Linux, also when only one of these is mentioned. Covers Raspberry Pi 3 B+ and QEMU aarch64, and how to add a board. Not for Yocto.
---

# Buildroot with TF-A, OP-TEE, U-Boot and signed FIT

The boot chain is a row of handoffs. Each stage trusts addresses, a device tree
and a key that another file defines. Most failures are two files that disagree,
or an image that still holds an old stage. Check these two before you theorise.

## Read what you need

Paths are relative to the directory of this file.

| Task | Read |
|---|---|
| Raspberry Pi 3 B+ | `references/rpi3.md` |
| QEMU aarch64 | `references/qemu.md` |
| Signing, keys, verified boot | `references/fit.md` |
| Hang, crash, silence, adding a board | `references/bring-up.md` |
| Trusted applications, with or without an SDK | `references/ta.md` |

The project's README and files win over this skill where they differ. Say so
when you notice a difference.

## Ground rules

- **Leave `buildroot/` unmodified.** Everything goes into `buildroot-external/`,
  so a Buildroot update stays a submodule change.
- **One variant per step, each with its own defconfig, board directory and
  output directory:** U-Boot only, then TF-A + OP-TEE, then signed FIT. Keep the
  earlier ones working. They are the reference when the next one fails.
- **Use shell for scripts**, as the trees do, not Python.
- **Diagnose from logs.** Ask for the serial log from power-on, and OP-TEE's log
  if it is separate. Do not name a cause that the log does not show; propose the
  next test that splits the possibilities.
- **Check option names in the sources.** `BR2_*` in `buildroot/`, `CONFIG_*` in
  `<output>/build/{uboot,linux}-*/`, `CFG_*` in `<output>/build/optee-os-*/`.
  Kconfig drops unknown options without an error, so a guess looks like success.
- **Ask before** writing to a block device, replacing a signing key or deleting
  an output directory. A lost key locks out devices that trust it.

## Build

From the project root:

```sh
O=$PWD/buildroot-output-<name>
make -C buildroot O=$O BR2_EXTERNAL=$PWD/buildroot-external <name>_defconfig
make -C buildroot O=$O 2>&1 | tee $O/build.log
```

After the first line, `make -C $O <target>` is enough.
Run the defconfig line again after editing a defconfig: `.config` does not
follow it.

## Rebuild the right thing

Buildroot does not rebuild a package when one of its dependencies changes. TF-A
packs OP-TEE and U-Boot into the firmware image, so **a change in either also
needs TF-A cleaned**. Otherwise the build succeeds and the board runs old code.

| Changed | Run `make -C $O ...` |
|---|---|
| `boot.cmd` | `host-uboot-tools-rebuild all` |
| Kernel fragment | `linux-reconfigure all` |
| U-Boot fragment, patch, control `.dts` or FIT key | `uboot-dirclean arm-trusted-firmware-dirclean all` |
| OP-TEE options | `optee-os-dirclean arm-trusted-firmware-dirclean all` |
| TF-A variables | `arm-trusted-firmware-dirclean all` |
| `config.txt` | `rpi-firmware-rebuild all` |
| `image.its`, `dt-fixups.dtsi`, genimage or post-image files | no target, plain `make` |
| Toolchain or architecture | `clean all` |

With changed `BR2_*` lines, load the defconfig first. If an update does not show
on the board, suspect an old file on the card before the change itself.

## Check

The scripts only read; the last one also writes the file you name. Run them from
the project root:

```sh
S=.claude/skills/buildroot-optee-fit/scripts
$S/check-tree.sh buildroot-external <name>_defconfig      # files agree, before building
$S/check-defconfig.sh buildroot-external/configs/<name>_defconfig $O   # dropped options
$S/check-images.sh $O                                     # images are current, FIT verifies
$S/fit-negative-test.sh $O /tmp/fitImage.bad              # a foreign key is rejected
```

If the skill is installed elsewhere, set `S` to `scripts/` in the skill's base
directory, which is shown when the skill loads.

Run the first two after changing the tree and the third after each build. Report
their output, also when something fails. `check-tree.sh` expects the layout and
names used in these trees; for another layout, make the same checks by hand.

On the target:

```sh
nproc                      # all CPUs: PSCI works
dmesg | grep -i psci
dmesg | grep -i optee      # initialized driver
ls /dev/tee*               # tee0 and teepriv0
xtest                      # read the summary, not just the exit
```

A boot to the login prompt does not prove OP-TEE works, and a good image that
boots does not prove verification works. For the second, boot the image from
`fit-negative-test.sh`: U-Boot must print `Failed to verify required signature`.

## Say what is not protected

State this whenever you describe security. Signed FIT covers kernel, device tree
and kernel command line only. It does not cover the root file system, nor the
firmware image that holds U-Boot and the public key, unless the SoC verifies
that itself. The TF-A `rpi3` port does not isolate the secure world at all.

## Finish

Report what changed, which commands ran with which result, and what was not
tested. Separate "built", "checked on the host" and "seen on the board".
