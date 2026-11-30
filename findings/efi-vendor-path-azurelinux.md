# EFI vendor path: azurelinux vs fedora

**Status:** resolved.

## Problem

After install, firmware NVRAM points at `EFI/azurelinux/shimx64.efi`, but
Fedora's Secure Boot-signed shim/grub RPMs install under `EFI/fedora/`.
If `EFI/azurelinux/` is empty, the system does not boot from the path
Anaconda registered.

## Cause

We exclude Azure Linux's unsigned `shim-x64` and `grub2-efi-x64` and use
Fedora's signed stack. Anaconda still creates an Azure Linux vendor NVRAM
entry. Path and files disagree until something copies the binaries.

## Fix

`kiwi/post-bootloader.sh` copies `shimx64.efi`, `shim.efi`, `grubx64.efi`,
and `mmx64.efi` from `EFI/fedora/` to `EFI/azurelinux/` when the
azurelinux copies are missing.

Do not reintroduce Azure's unsigned shim/grub just to skip this copy.

## Live disk image (issue #47)

The live disk ESP had the same defect in the other direction and
`post-bootloader.sh` never runs on that path. The Nov 30 live rootfs
held a shim and `BOOTX64.CSV` in `EFI/azurelinux` and a shim and
`fbx64.efi` in `EFI/BOOT`, with no `grubx64.efi` in either, and the
2026.11.16 VHDX did not boot on Hyper-V. The live kickstart `%post`
now copies the grub binaries from the `/usr/lib/efi` staging tree
into `EFI/fedora`, `EFI/azurelinux`, and `EFI/BOOT`, and
`scripts/check-esp-shim-grub.sh` (called by
`scripts/validate-live-qcow2.sh`) fails if any ESP directory holds
a shim or a `BOOT*.CSV` without it's grub. The staging `grub.cfg`
stub is not copied: it carries a package-time /boot UUID, and the
live image's real config is `/boot/grub2/grub.cfg`. The `%post`
generates a stub `grub.cfg` next to each grub copy instead, in the
shape `kiwi/post-bootloader.sh` writes, with the root filesystem
UUID from `/etc/fstab` and `prefix` set to `($dev)/boot/grub2`:
this kickstart has no separate `/boot` partition. A grub copy with
no `grub.cfg` beside it stops at a bare `grub>` prompt. A live ISO
dirinstall has no `/etc/fstab` at that point, so no stub is written
there.

Also rewrite every EFI stub `grub.cfg` (`EFI/azurelinux`, `EFI/BOOT`, and
`EFI/fedora` when present) to the final `/boot` filesystem UUID. Fedora's
shim fallback often loads `EFI/fedora/grub.cfg`. A stale package-time UUID
there drops GRUB to a bare `grub>` prompt
(`search.c: no such device: <stale-uuid>`). Confirmed on nested
host-partition QA.

## References

* `kiwi/post-bootloader.sh`
* `anaconda-kickstart-patterns.md`
* `uefi-bdsdxe-text-before-plymouth.md`
