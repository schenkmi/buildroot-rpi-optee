# Trusted applications

## Build a TA

**Default: build against the Buildroot output. No SDK is needed.** After a normal
`make`, `$O/host` holds the compiler, a Python with the modules for signing, and
the sysroot (`$O/staging` points to it) with `libteec` and the TA development kit.

TA only:

```sh
make -C ta CROSS_COMPILE=$O/host/bin/aarch64-linux- \
     PYTHON3=$O/host/bin/python3 \
     TA_DEV_KIT_DIR=$O/staging/lib/optee/export-ta_arm64 O=$PWD/out/ta
```

Linux program:

```sh
mkdir -p out
$O/host/bin/aarch64-linux-gcc -O2 -Wall -Ita/include -o out/app host/main.c -lteec
```

`$O` must be an absolute path. A project whose Makefile takes `SDK=` can use
`SDK=$O/host`, because an SDK is a packed copy of that directory. If it stops
because `relocate-sdk.sh` is missing, its check is too strict: only `make sdk`
creates that file, and it is needed only for a moved copy. Test for the
development kit instead:

```make
$(wildcard $(SDK)/*/sysroot/lib/optee/export-ta_arm64/mk/ta_dev_kit.mk)
```

- If the development kit is missing, check `BR2_TARGET_OPTEE_OS_SDK=y` (the
  default with OP-TEE) and that the build finished. For `libteec`, check
  `BR2_PACKAGE_OPTEE_CLIENT=y`.
- **Clean the TA after an OP-TEE rebuild.** Its make may not notice that the
  development kit changed.
- Use the output of the variant that runs on the board. `clean` in Buildroot
  removes the compiler and the kit too.
- Do not copy results into `$O/target` by hand; the next clean build loses them.

**Make an SDK only to build on another machine** or without the Buildroot tree:
`make -C $O sdk` writes `images/*_sdk-buildroot.tar.gz`. Unpack it, run
`relocate-sdk.sh`, and use its directory in place of `$O/host`; the sysroot is
`<sdk>/*/sysroot`. Make a new one after each OP-TEE change.

## Install

Install the result as `/lib/optee_armtz/<uuid>.ta`. The file name must be the
UUID. For a TA that ships with the image, write a package in
`buildroot-external/package/`; `package/optee-examples` in Buildroot shows how.

## Writing one

- Check `types` against `TEE_PARAM_TYPES(...)` in each command, first.
- Parameters are memory shared with Linux, which can change them at any time.
  Copy input into the TA before checking and using it.
- Check sizes before calling crypto functions. A wrong size panics the TA.
- Return `TEE_ERROR_SHORT_BUFFER` with the needed size if a buffer is too small.
- Generate private keys in the TA, restrict them to `TEE_USAGE_SIGN`, and never
  return them. `TEE_AsymmetricSignDigest()` takes a finished hash.
- Object attributes such as ECC coordinates come without leading zero bytes.
  Align them to the right.
- For new signing work use ECDSA. FIPS 186-5 no longer approves DSA for creating
  signatures.

## Errors

| Seen | Usual cause |
|---|---|
| `0xffff0008` on open session | TA not in `/lib/optee_armtz`, wrong UUID, or `tee-supplicant` not running |
| `0xffff000f` on open session | TA signed with a key that this OP-TEE does not trust |
| `0xffff3024` | the TA panicked; see OP-TEE's log |

Raise the TA's log level with `CFG_TEE_TA_LOG_LEVEL` in its Makefile.

## Before production

- **By default TAs are signed with OP-TEE's published test key**, so anybody can
  make one that the system accepts. Set your own through
  `BR2_TARGET_OPTEE_OS_ADDITIONAL_VARIABLES="TA_SIGN_KEY=/path/ta.pem"`, and pass
  the same `TA_SIGN_KEY` to builds outside Buildroot.
- **OP-TEE copies the file named by `TA_SIGN_KEY` into the development kit, so
  `$O/staging` and any SDK archive then contain your private key.** For an SDK
  that you hand out, build OP-TEE with `TA_PUBLIC_KEY` set to the real public key
  and `TA_SIGN_KEY` to a dummy, and sign the TAs separately.
- After changing the key, rebuild OP-TEE, TF-A and every TA, `optee-test` too.
- Any program that can open `/dev/tee0` can call the TA. Restrict the device or
  check the caller's identity in `TA_OpenSessionEntryPoint()`.
- Secure storage is only as good as the hardware key and the port. On QEMU and
  the Pi 3 it is a test.
