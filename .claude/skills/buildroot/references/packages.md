# Packages

## Before writing one

Search `<buildroot>/package/` for the software and for one that uses the same
build system. Copy the structure of a recent, similar package. Python and Perl
packages: `utils/scanpypi`, `utils/scancpan`.

## Files

```
<external>/package/libfoo/Config.in      menu entry
<external>/package/libfoo/libfoo.mk      recipe
<external>/package/libfoo/libfoo.hash    checksums
<external>/package/libfoo/0001-*.patch   patches, applied in order
<external>/Config.in    source "$BR2_EXTERNAL_<NAME>_PATH/package/libfoo/Config.in"
<external>/external.mk  include $(sort $(wildcard $(BR2_EXTERNAL_<NAME>_PATH)/package/*/*.mk))
```

Kconfig writes the variable as `$BR2_...`, make as `$(BR2_...)`.

The directory, the `.mk` file and the variables must match: `lib-foo` gives
`LIB_FOO_VERSION` and `BR2_PACKAGE_LIB_FOO`. If they do not, the package is
silently never built. Do not reuse a name that exists in Buildroot.

## Config.in

```
config BR2_PACKAGE_LIBFOO
	bool "libfoo"
	depends on BR2_INSTALL_LIBSTDCPP
	depends on BR2_TOOLCHAIN_HAS_THREADS
	select BR2_PACKAGE_ZLIB
	help
	  What it is, in one or two lines.

	  https://example.org/libfoo

comment "libfoo needs a toolchain w/ C++, threads"
	depends on !BR2_INSTALL_LIBSTDCPP || !BR2_TOOLCHAIN_HAS_THREADS
```

- `select` libraries; `depends on` for toolchain, architecture and large things.
- `select` ignores the `depends on` of what it selects. Repeat those lines here.
- Indent with one tab; help text with one tab and two spaces.

## Recipe, CMake example

```make
################################################################################
#
# libfoo
#
################################################################################

LIBFOO_VERSION = 1.2.3
LIBFOO_SITE = $(call github,example,libfoo,v$(LIBFOO_VERSION))
LIBFOO_LICENSE = MIT
LIBFOO_LICENSE_FILES = LICENSE
LIBFOO_INSTALL_STAGING = YES
LIBFOO_DEPENDENCIES = host-pkgconf zlib

ifeq ($(BR2_PACKAGE_OPENSSL),y)
LIBFOO_DEPENDENCIES += openssl
LIBFOO_CONF_OPTS += -DWITH_TLS=ON
else
LIBFOO_CONF_OPTS += -DWITH_TLS=OFF
endif

$(eval $(cmake-package))
```

| Build system | Macro |
|---|---|
| CMake, Meson, autotools | `cmake-package`, `meson-package`, `autotools-package` |
| Plain Makefile, prebuilt files, scripts | `generic-package` |
| Python, Go, Rust | `python-package`, `golang-package`, `cargo-package` |
| Kernel module | `kernel-module`, then `generic-package` |
| Own Kconfig | `kconfig-package` |

- **Every `select` of a library also needs an entry in `_DEPENDENCIES`.** The
  first enables it, the second builds it first. Without it, the build works or
  fails by chance.
- **State both branches of an optional feature**, as above. Otherwise the
  configure step finds whatever happens to be built already.
- Libraries need `_INSTALL_STAGING = YES`, or others cannot link to them.
- Set variables with `=` or `+=`, not `:=`. Buildroot evaluates them late.

A `generic-package` gets nothing for free:

```make
define FOO_BUILD_CMDS
	$(TARGET_MAKE_ENV) $(MAKE) $(TARGET_CONFIGURE_OPTS) -C $(@D)
endef

define FOO_INSTALL_TARGET_CMDS
	$(INSTALL) -D -m 0755 $(@D)/foo $(TARGET_DIR)/usr/bin/foo
endef
```

`TARGET_CONFIGURE_OPTS` passes the cross compiler and flags. A Makefile that
sets `CC = gcc` needs it on the command line, as here. Lines inside `define`
start with a tab, and shell variables are written `$$var`.

Not `/usr/local`, no `strip`, no `chown`: Buildroot strips itself, and files in
`target/` belong to the build user. Ownership goes into `_PERMISSIONS`.

## Where the source comes from

| Source | Variables |
|---|---|
| Release archive | `_SITE`, `_SOURCE`, with a `.hash` file |
| Git | `_SITE = https://...git`, `_SITE_METHOD = git`, `_VERSION` a full commit hash or tag, never a branch |
| In the project | `_SITE = $(BR2_EXTERNAL_<NAME>_PATH)/src/foo`, `_SITE_METHOD = local` |

A branch name as version is not reproducible: the archive is cached, so new
commits are ignored on one machine and used on the next.

For `local`, use `<pkg>-rebuild all` after editing. Files deleted in the source
stay in the build directory until `<pkg>-dirclean`.

## Hash file

```
# Locally calculated
sha256  <64 hex digits>  libfoo-1.2.3.tar.gz
sha256  <64 hex digits>  LICENSE
```

Fields are separated by two spaces. Run `make <pkg>-source`, take the file from
the download directory and compute it with `sha256sum`. Compare with the hash the
project publishes, if there is one. If a known hash stops matching, find out why.
Do not just replace it: a changed release archive is a warning sign.

## Services and users

```make
define FOO_INSTALL_INIT_SYSTEMD
	$(INSTALL) -D -m 0644 $(FOO_PKGDIR)/foo.service \
		$(TARGET_DIR)/usr/lib/systemd/system/foo.service
endef

define FOO_INSTALL_INIT_SYSV
	$(INSTALL) -D -m 0755 $(FOO_PKGDIR)/S50foo $(TARGET_DIR)/etc/init.d/S50foo
endef

define FOO_USERS
	foo -1 foo -1 * /var/lib/foo - - Foo daemon
endef

define FOO_PERMISSIONS
	/var/lib/foo d 0750 foo foo - - - - -
endef
```

Buildroot runs only the one for the chosen init system.

## Kernel options

```make
define FOO_LINUX_CONFIG_FIXUPS
	$(call KCONFIG_ENABLE_OPT,CONFIG_CAN)
endef
```

Out-of-tree module: `$(eval $(kernel-module))` before
`$(eval $(generic-package))`. The dependency on `linux` comes by itself.

## Test

```sh
make -C <output> libfoo-dirclean libfoo
make -C <output> libfoo-show-info
cat <output>/build/libfoo-*/.files-list.txt
```

Then build it once in an empty output directory with a small defconfig. That is
the only proof that the dependencies are complete. For several toolchains, use
`utils/test-pkg -c <snippet> -p libfoo`.

## Licences

Set `_LICENSE` with SPDX names, `_LICENSE_FILES`, and `_REDISTRIBUTE = NO` for
proprietary code. `make legal-info` collects sources and texts; read the
warnings. `make show-info | utils/generate-cyclonedx` makes an SBOM.
