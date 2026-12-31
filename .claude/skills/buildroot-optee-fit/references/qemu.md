# QEMU aarch64 `virt`

    qemu_fw.bios: BL1 -> BL2 -> BL31 -> BL32 (OP-TEE) -> BL33 (U-Boot) -> Linux

TF-A platform `qemu`, OP-TEE platform `vexpress-qemu_armv8a`, U-Boot
`qemu_arm64`. Start with `<output>/images/start-qemu.sh`; quit with Ctrl-A X.
Extra options are passed on: `-s -S` waits for gdb.

| Address | Content |
|---|---|
| `0x0e000000`, 1 MiB | TF-A, secure RAM |
| `0x0e100000`, 15 MiB | OP-TEE, secure RAM |
| `0x40000000` | start of RAM, device tree from QEMU |
| `0x42000000`, 2 MiB | OP-TEE shared memory |
| `0x44000000` | kernel |
| `0x50000000` | `fitImage` while loading |
| `0x60000000` | U-Boot |

- The machine needs `secure=on`. The secure UART goes to `images/optee.log`:
  read it for OP-TEE and TA messages, they are not on the terminal.
- **Do not load the kernel at U-Boot's default `0x40400000`.** It can reach
  OP-TEE's shared memory from there.
- U-Boot is at `0x60000000`, so QEMU needs more than 512 MiB of RAM.
- Without FIT, QEMU generates the device tree and TF-A and OP-TEE add their
  nodes. `boot.cmd` patches nothing and boots with `${fdtcontroladdr}`.
- **With FIT, the tree is fixed** in `qemu-virt-optee.dts`, because nobody can
  sign a tree made at run time. It describes 4 CPUs, 1 GiB and virtio on PCI.
  After changing `-smp`, `-m`, `CFG_SHMEM_*` or `CFG_CORE_ASYNC_NOTIF_GIC_INTID`,
  change it too. To compare: `-M virt,secure=on,dumpdtb=virt.dtb`.
- EFI messages before `Booting bootflow ... with script` are harmless.

To exchange the signed image without a rebuild:

```sh
$O/host/bin/mcopy -o -i $O/images/disk.img@@512 /tmp/fitImage.bad ::fitImage
```

`make` restores the good one. QEMU has no secret hardware key and no verified
boot below TF-A: it tests function, not security.
