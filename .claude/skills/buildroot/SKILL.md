---
name: buildroot
description: Work with Buildroot for embedded Linux - configure and build, add or change packages (.mk, Config.in, .hash), keep a br2-external tree, customise the root file system, kernel and BusyBox, find out what to rebuild, debug build failures, shrink images, and update Buildroot. Use whenever a task touches Buildroot, a BR2_ option, a defconfig, br2-external, a rootfs overlay, post-build or post-image scripts, genimage, or output/target, also if the user only pastes a failing build log. Not for Yocto or BitBake.
---

# Buildroot

Buildroot builds everything once, in dependency order, into shared directories.
It does not track what a change affects. Most wasted time comes from expecting
that it does, or from editing files that the next clean build deletes.

If a skill for a specific board or boot chain is installed as well, such as
`buildroot-optee-fit`, use it for firmware, signing and trusted applications.

## Read what you need

Paths are relative to the directory of this file.

| Task | Read |
|---|---|
| Add or change a package, kernel modules, licences | `references/packages.md` |
| Root file system, users, services, kernel and BusyBox configuration, images | `references/system.md` |
| Build fails, program fails on target, image too large, slow builds | `references/debugging.md` |
| Update Buildroot | `references/update.md` |

The manual that belongs to the checkout is in `<buildroot>/docs/manual/*.adoc`.
Search it before relying on memory: options and rules change between releases.

## Find the layout first

Look for these before running anything, and tell the user what you found:

- **Buildroot**: the directory with `package/` and `Config.in`. Its version is
  `BR2_VERSION` in `Makefile`. Often a git submodule.
- **External tree**: the directory with `external.desc`. The `name:` in it gives
  the variable `BR2_EXTERNAL_<NAME>_PATH`.
- **Output**: the directory with `.config`, `build/`, `target/`, `images/`. There
  may be several, one per variant.

The project's README wins over this skill where they differ.

## Ground rules

- **Do not edit Buildroot itself** if there is an external tree. Packages,
  defconfigs, patches and board files go there, and an update stays simple.
- **Never edit `output/` as the solution.** `build/`, `target/`, `staging/` and
  `host/` are generated. A change there is fine as a quick test; then move it to
  a patch, overlay, package or configuration file.
- **Use one output directory per configuration.** `O=` and `BR2_EXTERNAL=` are
  taken relative to the Buildroot directory, so pass absolute paths.
- **Check that options exist** with `grep -rn 'config BR2_...' <buildroot>`.
  Kconfig drops unknown options and those with unmet dependencies silently.
- **Do not run Buildroot as root**, and do not hide errors with `|| true`,
  disabled hash checks or removed `depends on` lines.
- **Ask before** `make clean`, deleting an output directory, or writing to a
  block device. A full build can take hours.
- Write project scripts in shell unless the project does otherwise.

## Configure and build

```sh
make -C <buildroot> O=<abs output> BR2_EXTERNAL=<abs external> <name>_defconfig
make -C <output> 2>&1 | tee <output>/build.log
```

After the first line, `make -C <output> <target>` is enough. Run the defconfig
line again after editing a defconfig, because `.config` does not follow it.

To change options, edit the defconfig by hand and load it again. That is
reproducible and works without a terminal menu. `make savedefconfig` also works,
but it **rewrites the file it was loaded from, sorted and without comments**.
Write to another file and copy the new lines over if comments matter:

```sh
make -C <output> savedefconfig BR2_DEFCONFIG=/tmp/new_defconfig
```

Then run `check-defconfig.sh`, see [Check your work](#check-your-work).

## Rebuild the right thing

| Changed | Run `make -C <output> ...` |
|---|---|
| Overlay, post-build, post-image, genimage file | plain `make` |
| New package enabled | plain `make`, and rebuild packages that could now use it |
| Sub-option of a package | `<pkg>-dirclean all` |
| Package's `.mk`, version, hash or patches | `<pkg>-dirclean all` |
| Source of a local or overridden package | `<pkg>-rebuild all`; `-reconfigure` if build files changed |
| Kernel, BusyBox or U-Boot configuration fragment | `<pkg>-reconfigure all` |
| A library whose interface changed | `<pkg>-dirclean`, the same for its users, then `all` |
| Package disabled or removed | `clean all`; its files stay in `target/` otherwise |
| Architecture, toolchain, C library, init system, skeleton | `clean all` |

- `<pkg>-rebuild` alone does not renew the images. Always add `all`.
- `<pkg>-dirclean` alone rebuilds nothing. It also does not remove the package's
  files from `target/`.
- Users of a library: `make -C <output> <pkg>-show-recursive-rdepends`.
- If an error makes no sense after several partial rebuilds, repeat it in a new
  output directory before you look for a bug. That also leaves the old one intact.

## Develop a component in place

Point Buildroot to a working copy in `<output>/local.mk`:

```make
LIBFOO_OVERRIDE_SRCDIR = /home/me/src/libfoo
```

Then `make -C <output> libfoo-rebuild all` copies the changes and builds. The
package's patches are **not** applied to this source. Remove the line and run
`libfoo-dirclean all` at the end, or the image is not reproducible.

## Look things up

```sh
make -C <output> printvars VARS='LIBFOO_%'      # variables as Buildroot sees them
make -C <output> <pkg>-show-info                # version, dependencies, licence (JSON)
make -C <output> <pkg>-show-depends             # why is it built: -show-rdepends
grep -l 'usr/bin/foo' <output>/build/*/.files-list.txt    # who installed this file
```

## Check your work

From the project root:

```sh
S=.claude/skills/buildroot/scripts
$S/check-external.sh <external>                 # tree is consistent
$S/check-defconfig.sh <defconfig> <output>      # no option was dropped
<buildroot>/utils/check-package -b <files>      # coding style, -b for external trees
```

If the skill is installed elsewhere, set `S` to `scripts/` in the skill's base
directory, which is shown when the skill loads.

`check-package` needs the Python modules `magic` and `flake8` for some files. If
it cannot run, say so. `utils/docker-run` has everything it needs.

Then build, look at the result in `target/` or `images/`, and test on the target
or in QEMU. Report separately what was built, what was seen running, and what was
not tested.
