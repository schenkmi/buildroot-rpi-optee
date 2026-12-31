# Updating Buildroot

Work on a branch, with a new output directory, and keep the old output until the
new image runs. It is the reference if something behaves differently.

1. Note the old state: Buildroot version, `make show-info > old.json`, a copy of
   `.config` and the size reports.
2. Read `docs/manual/migrating.adoc` for every release in between, and the
   `Config.in.legacy` entries. `CHANGES` lists removed and renamed packages.
3. Move the submodule or checkout to the release tag. Go to a point release of an
   LTS branch if the product needs security fixes with few changes.
4. Load each defconfig, then `check-defconfig.sh`. For each lost option,
   look in `Config.in.legacy` for the new name. If `BR2_LEGACY=y` appears in
   `.config`, the build stops until all old options are gone.
5. Check the external tree: patches still apply (`make <pkg>-patch`), no package
   has meanwhile been added to Buildroot under the same name, hashes of Git, Go
   and Cargo archives may have a new suffix.
6. Build, compare versions with `show-info`, and test on the target.

Options called "latest" move kernel, bootloader or firmware together with
Buildroot. Pin them before the update, and change them afterwards one at a time.
Otherwise a boot failure has several possible causes.

Tell the user which package versions changed, which options were lost or renamed,
and what was not tested.
