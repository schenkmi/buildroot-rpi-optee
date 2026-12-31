# Debugging

## A build fails

1. **Find the first error**, not the last line. With parallel jobs, `Error 2` at
   the end only reports it:

   ```sh
   grep -nE '>>> |error:|Error [0-9]|No rule to make|not found|undefined reference' build.log | less
   ```

   The `>>>` line above it names the package and the step.
2. Repeat only that package, with one job and full output:

   ```sh
   make -C <output> <pkg>-dirclean
   make -C <output> <pkg> V=1 BR2_JLEVEL=1 2>&1 | tee /tmp/pkg.log
   ```

   If it passes with one job, the package has a parallel build fault:
   `<PKG>_MAKE = $(MAKE1)`.
3. Read the build system's own log in `<output>/build/<pkg>-*/`: `config.log`,
   `meson-logs/meson-log.txt`, `CMakeFiles/CMakeConfigureLog.yaml`.
4. Say which line of the log supports the cause you name. If none does, propose
   the next test instead.

| Seen | Usual cause |
|---|---|
| Header or library not found | missing in `_DEPENDENCIES`, or the library lacks `_INSTALL_STAGING = YES` |
| `cannot execute binary file`, `Exec format error` | a target program is run on the host: use the `host-` package |
| Paths like `/usr/include`, "unsafe for cross-compilation" | the package looks at the host: fix its configure options |
| `incompatible` library while linking | host library or leftovers of another architecture |
| `Hunk FAILED` | patch does not fit the version; redo it, do not delete it |
| `No hash found`, wrong hash | see `packages.md`; also a login page saved as an archive |
| `make: *** No rule to make target '<pkg>'` | `.mk` not included, or names do not match |
| Package builds but is not in the image | option off, or `all` was missing |
| Option missing in the menu | unmet dependency: `/` in `menuconfig` shows it |
| `No space left on device` in an image | raise `BR2_TARGET_ROOTFS_EXT2_SIZE` |
| Works here, fails in CI | undeclared dependency, or a Git branch as version |

## A program fails on the target

- `not found` although the file exists: its loader or a library is missing.

  ```sh
  <output>/host/bin/<tuple>-readelf -d <output>/target/usr/bin/foo | grep NEEDED
  <output>/host/bin/<tuple>-readelf -l <output>/target/usr/bin/foo | grep interpreter
  ```

- `target/` holds stripped files. For debugging use the unstripped ones in
  `staging/` or `build/`:

  ```sh
  # target, needs BR2_PACKAGE_GDB=y and BR2_PACKAGE_GDB_SERVER=y
  gdbserver :1234 /usr/bin/foo
  # host, needs BR2_PACKAGE_HOST_GDB=y or the gdb of an external toolchain
  <output>/host/bin/<tuple>-gdb -ex 'set sysroot <output>/staging' \
      -ex 'target remote <ip>:1234' <output>/build/foo-*/foo
  ```

  `BR2_ENABLE_DEBUG=y` adds symbols; it needs a full rebuild.
- `target/` is not a root file system: owners and device nodes are missing. For
  NFS or chroot, unpack `images/rootfs.tar` as root.
- Compare checksums of the program on the target and in `target/` before
  concluding that a fix did not work.

## Image size

`make graph-size` writes `graphs/file-size-stats.csv` and
`package-size-stats.csv`. Keep a copy before a change and compare with
`utils/size-stats-compare`. Start with the largest package's sub-options, then
locales, then `BR2_OPTIMIZE_S`.

## Build time

`make graph-build` shows where it goes. What helps, in this order: a prebuilt
external toolchain, a shared `BR2_DL_DIR`, and ccache with `BR2_CCACHE=y`. With
ccache and several output directories, keep `BR2_CCACHE_USE_BASEDIR=y`.
`BR2_PER_PACKAGE_DIRECTORIES=y` permits `make -j<n>` at the top level. It is
marked experimental, and it exposes undeclared dependencies.
