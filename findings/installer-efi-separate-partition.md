# Installer: /boot/efi must be on a separate partition

**Status:** Second fix staged 2026-11-30 (issue #7). Bare `reqpart`
(2026-08-07) did not fix GNOME Boxes. Replaced with explicit
`part /boot/efi` and `part /boot`, plus `disk_label_type = gpt` in
`kiwi/azurelinux.conf`. Review pass the same day: the headless test
renderer was fixed to strip the product storage commands from its
autopart overlay (the old overlay kept them, and the rendered file
failed ksvalidator), and the mechanism notes below were corrected
against the Anaconda 44.9 sources. Needs installer ISO rebuild and
a Boxes retest.

## Symptom

Interactive install of the installer ISO (UEFI). In Installation Destination,
choose the disk, use all free space / automatic layout, **Standard Partition**.
Anaconda reports that `/boot/efi` must be on a separate partition (or LV) and
will not let the layout complete. User reports this as a regression.

On the post-`reqpart` ISO from release `2026.08.07` the same error also
shows on Replace Existing Linux system(s) with LVM selected. Custom
partitioning with a manual EFI System Partition works. See issue #7 for
the screenshots.

**Not seen** on clean-room QEMU install of the same `2026.08.07` ISO when
using **LVM** (ESP on `vda1`, `/boot` on `vda2`, LVM root). Failure is
Standard Partition path in GNOME Boxes.

## Product kickstart (before first fix)

`kiwi/azl-install.ks.in` had **no** `clearpart` / `autopart` / `part` /
`reqpart` so the TUI owned disk pick and layout. Only bare:

```
bootloader
```

Upstream Microsoft `azl-install.ks` always creates ESP explicitly:

```
clearpart --all --initlabel
part /boot/efi --fstype=efi --size=600
part /boot --fstype=ext4 --size=1024
```

(or `autopart --type=lvm` in the encrypted variant).

Live kickstart already had `reqpart` next to its `clearpart`/`part` lines.

## Cause (Anaconda)

Checker `verify_mountpoints_not_on_root()` errors when `/boot/efi` is missing
from the proposed mountpoints on UEFI (`STORAGE_MUST_NOT_BE_ON_ROOT`). This
project asks for that check itself: `kiwi/azurelinux.conf` sets
`must_not_be_on_root = /boot /boot/efi`. The checker is right. The layout
is wrong. The test is presence, not provenance: a mountpoint missing
from `storage.mountpoints` at validation time fails, whichever task
was supposed to create it.

## Why bare `reqpart` did not fix Boxes (2026-11-30)

Read against upstream Anaconda sources (`rhinstaller/anaconda`,
`pyanaconda/modules/storage/partitioning/`):

1. `reqpart` alone does not mean automatic partitioning. The partitioning
   factory (`factory.py`, `get_method_for_kickstart()`) maps a kickstart
   with only `reqpart` to `PartitioningMethod.CUSTOM`. `autopart` maps
   to AUTOMATIC. No `autopart`, no automatic method.
2. In CUSTOM, `CustomPartitioningTask._execute_reqpart()` schedules the
   platform partitions against `get_candidate_disks()`: partitioned
   disks with a free region over 500 MiB and a free primary slot, picked
   at kickstart time. That is before the user picks a disk or a scheme
   in the TUI, and it is not the layout the user then builds.
3. Guided partitioning is a different task, and it does not consume
   kickstart requests at all, `reqpart` or `part`.
   `AutomaticPartitioningTask` clears non-existent devices on
   purpose (its init config sets `clear_non_existent`; the code
   comment says autopart removes what was scheduled 'to make room
   for autopart') and builds its layout from
   `get_default_partitioning()`: the platform partitions plus the
   product `default_partitioning` from the Anaconda config. On
   X86EFI the platform list is an ESP (500 MiB, grows to 600 MiB)
   and `/boot` (2 GiB), both above the `req_partition_sizes` floor
   in `kiwi/azurelinux.conf`. So a completed guided layout carries
   the ESP at platform sizes, on the disks the user selected,
   whether or not the kickstart asked for one. Verified at the
   `anaconda-44.9` tag (the Fedora 45 generation this installer
   ships) and at the default-branch commit `cbcf35b`.
4. Pykickstart documents `reqpart` as a custom-layout command: it
   'only creates platform-specific partitions and leaves the rest of
   the drive empty, allowing you to create a custom layout.' RHEL 8.4
   release notes (BZ1954408) say the same from the other side: use
   `reqpart` in a kickstart to get manual partitioning instead of
   implicit `autopart`.

So the failing schedule in the issue is not a completed guided
layout. It is the schedule in place when the spoke validates, and
until a guided run replaces it, that is the kickstart (custom)
schedule. In that schedule `reqpart` is a guess made at kickstart
time against candidate disks. On a blank Boxes disk there may be
no candidate, nothing is scheduled, and the checker reports the
missing ESP. `reqpart` was the wrong tool for that schedule.

It looked right because the QEMU paths that pass never test it:

- `scripts/qemu-headless-install-to-qcow2.sh` injects `ignoredisk`,
  `clearpart --all --initlabel` and `autopart --type=plain` into the
  product kickstart, so that path runs AUTOMATIC and creates the
  ESP itself. Until 2026-11-30 the renderer also kept the product
  storage commands next to the injected `autopart`. That file does
  not parse: ksvalidator (RHEL9 and F41 handlers) rejects it with
  'The part and autopart commands can't be used at the same time',
  because `part` and `reqpart` conflict with `autopart` in
  pykickstart. The renderer now strips the product storage commands
  before adding its own block, and the script validates the
  rendered file with ksvalidator when it is available. Either way
  the path proves the automatic layout only, never the product
  kickstart's own storage lines.
- `scripts/qemu-install-to-hostpart.sh` exposes one host partition as
  a whole NVMe disk, with explicit OVMF pflash and fresh OVMF vars.
- Both use fresh disks. No leftover partition table, no second disk,
  no reused layout.

## Why Boxes is different

- The installer ISO is an unknown OS to libosinfo, so Boxes creates a
  generic domain (this project has seen `boxes-unknown` domains in
  `findings/hypervisor-mouse-ps2-boxes.md`). Boxes picks firmware from
  libosinfo: EFI by default only when osinfo-db reports the OS
  supports or requires it. A known Fedora ISO and an unknown ISO do
  not get the same domain.
- Boxes creates the disk image once and keeps it across install
  attempts. A second attempt is a pre-partitioned disk, which is the
  Replace Existing case in issue #7, not a blank disk.
- The project QEMU scripts set the firmware, disk bus, disk label
  state and kickstart storage explicitly. Boxes sets none of that
  for an unknown ISO.

I suspect the Boxes failures are the combination: a generic domain, a
reused or oddly labelled disk, and a kickstart whose only ESP request
was a custom-partitioning command the guided layout does not use.

## Fix (2026-11-30)

In `kiwi/azl-install.ks.in`, replace bare `reqpart` with the explicit
partitions upstream ships, at upstream sizes:

```
bootloader
part /boot/efi --fstype=efi --size=600
part /boot --fstype=ext4 --size=1024
```

An explicit `part` is a device request with a mountpoint, so both
mountpoints sit in the kickstart schedule itself, at the sizes this
project already requires in `kiwi/azurelinux.conf`
(`req_partition_sizes`: `/boot` 1 GiB, `/boot/efi` 600 MiB). That
schedule is what the checker validates when the spoke completes on
the kickstart partitioning, and it is the layout an unattended
kickstart install would use. The guided layouts do not read these
lines; they get the ESP from the platform requests in point 3
above. The lines still earn their place: they fix the schedule the
user starts from, and they pin the product sizes there instead of
the platform defaults.

In `kiwi/azurelinux.conf`, add `disk_label_type = gpt` under
`[Storage]`. `disk_label_type` is a stock Anaconda key: upstream
`data/anaconda.conf` documents it under `[Storage]` (`gpt` prefers
GPT, `mbr` prefers MBR). X86EFI stage1 requires a GPT disk (`X86EFI`
in `platform.py` allows only `gpt`). A fresh Boxes qcow has no disk
label at all, so the default label type decides whether the ESP has
a valid home.

Still no `clearpart` / `autopart`. Do **not** re-add bare-metal-unsafe
`clearpart --all` to the product ks. Disk pick and the root layout
stay interactive in the TUI.

## Workaround on current release ISO (`2026.08.07`)

Use Custom partitioning and create an EFI System Partition + `/`
yourself. That path works in Boxes today.

## Verification (next installer ISO)

- Boxes, fresh VM and fresh disk: Standard Partition + use all free
  space completes.
- Boxes, second attempt on the same disk: Replace Existing Linux
  system(s) + LVM completes.
- Boxes / QEMU UEFI: LVM path still works (no regression).
- Installed system has vfat ESP at `/boot/efi` and `EFI/azurelinux`
  bootloader files from `post-bootloader.sh`.
- Bare metal: disk pick still interactive, no disk is cleared by the
  kickstart itself. On a multi-disk box, the ESP and `/boot` land on
  the disk the user picks.

Done before the rebuild: the rendered product kickstart passes
`ksvalidator` (pykickstart, RHEL9 and F41 handlers, exit 0), and
the headless renderer's overlay passes both handlers after the
strip described above (the pre-fix overlay fails both with the
part/autopart conflict).

## Related

- Issue #7
- `findings/anaconda-kickstart-patterns.md` (storage interactive policy)
- `findings/efi-vendor-path-azurelinux.md`
- `findings/installer-iso-2026.08.07-verify.md`
- Upstream: `reference/azl-installer/azl-install.ks`
- Upstream Anaconda: `pyanaconda/modules/storage/partitioning/factory.py`,
  `custom/custom_partitioning.py`, `automatic/automatic_partitioning.py`,
  `checker/utils.py`, `platform.py`
