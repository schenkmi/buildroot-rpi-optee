# System, kernel and images

## Which mechanism

| Need | Use |
|---|---|
| A static file, configuration, script | overlay: `BR2_ROOTFS_OVERLAY` |
| Change or remove a file made by a package | first the package's options, then a post-build script |
| Software | a package, never a binary in an overlay |
| Owner, mode, device node | `BR2_ROOTFS_DEVICE_TABLE` |
| Users | `BR2_ROOTFS_USERS_TABLES` |
| Partitioned image | `genimage` from a post-image script |

Order: packages, overlays, post-build scripts, file system images, post-image
scripts. A post-build script therefore sees the overlay's files.

- **Overlay files lose their mode.** Buildroot sets `0644`, or `0755` if the file
  is executable, and owner root. A key or password file with `0600` becomes
  readable by everyone. Set such modes in `BR2_ROOTFS_DEVICE_TABLE`:
  `/etc/foo.key f 0600 root root - - - - -`.
- With merged `/usr`, an overlay must not contain `/bin`, `/sbin` or `/lib`. Use
  `/usr/bin` and so on.
- Git does not store empty directories. Put a file called `.empty` in it;
  Buildroot leaves that file out.
- A file deleted from the overlay stays in `target/` until a clean build.

## Scripts

They run from the Buildroot directory. The first argument is `target/` for
post-build and `images/` for post-image. `HOST_DIR`, `TARGET_DIR`,
`BINARIES_DIR`, `BUILD_DIR` and `BR2_CONFIG` are set.

- Start with `set -eu`. A failure that goes unnoticed ends up in the image.
- They run on every `make`: a script that appends to a file must first check
  whether the line is there.
- Use the tools in `${HOST_DIR}/bin` and enable the matching host package.
- `BR2_ROOTFS_POST_SCRIPT_ARGS` goes to all scripts.

## Kernel, BusyBox, U-Boot

Use a defconfig plus small fragments, one per topic:

```
BR2_LINUX_KERNEL_CONFIG_FRAGMENT_FILES="$(BR2_EXTERNAL_<NAME>_PATH)/board/<b>/linux.fragment"
BR2_PACKAGE_BUSYBOX_CONFIG_FRAGMENT_FILES="..."
BR2_TARGET_UBOOT_CONFIG_FRAGMENT_FILES="..."
```

To find the option: `make linux-menuconfig`, then `make linux-diff-config` shows
the difference as a fragment. A change made in `linux-menuconfig` lives in
`build/` only and is lost on the next clean.

After `make linux-reconfigure all`, compare each fragment line with
`<output>/build/linux-*/.config`. Kconfig drops options with unmet dependencies.

Patches for any package go to `<dir>/<package>/*.patch` with
`BR2_GLOBAL_PATCH_DIR="<dir>"`. Kernel headers of the toolchain must not be newer
than the running kernel.

## Reproducible images

Pin versions of kernel, bootloaders and Git sources. Options named "latest"
change with the Buildroot version. Add hashes for custom versions through
`BR2_GLOBAL_PATCH_DIR/<package>/<package>.hash` and set
`BR2_DOWNLOAD_FORCE_CHECK_HASHES=y`. Keep `dl/` or an own mirror
(`BR2_PRIMARY_SITE`): upstream archives disappear.

## Before shipping

Check for an empty or known root password, SSH that permits root login, SSH host
keys inside the image, debug tools, and a serial console with a login. Never put
a password or private key into a defconfig, overlay or package that is in git.
`make pkg-stats` lists known CVEs for the enabled packages.
