# KIWI-NG installer build

**Status:** Active installer path

## Context

The installer ISO uses KIWI-NG (`python3-kiwi`, `kiwi-ng system build`),
matching the tool Microsoft's own Azure Linux installer ISO uses.
Description files live under `kiwi/`
(`azl-desktop-installer.kiwi`, `config.sh`, `azl-install.ks.in`,
`grub_template.cfg`, launcher, post scripts). They are adaptations of
`microsoft/azurelinux` `base/images/vm-iso-installer/`.

There is no separate `azl-install-encrypted.ks.in` in-tree. `config.sh`
duplicates the rendered kickstart for the launcher's second option.

The live ISO and disk images use Lorax/livemedia-creator. Do not
conflate the two build paths.

## Container and binary issues

* Fedora's `python3-kiwi` installs the binary as `/usr/bin/kiwi-ng-3`,
  not `kiwi-ng`. Use `command -v` fallback in the workflow.
* `isomd5sum` required for `mediacheck="true"`. Without it:
  `KiwiRuntimeError: Required tool implantisomd5 not found`.
* `qemu-img` required for the FAT EFI system partition image.
* `e2fsprogs` required for `mkfs.ext4`.
* `mtools`/`mcopy` required. Read KIWI source before assuming the
  package list is complete.
* Pin the build container to stable Fedora (`RELEASE_TYPE=stable`) in
  both installer and live workflows. A development Fedora tag replaced
  glibc/coreutils/rpm mid-container and broke `/workspace` bind-mounts.
* `/workspace` mkdir race: run `mkdir -p /workspace` before `dnf5
  install` (while the mount is fresh), with a retry loop.

## KIWI DNF5 compatibility

* `--disable-plugin=priorities,versionlock` causes failures. KIWI
  hard-codes this argument; current libdnf5 no longer ships either
  legacy plugin and treats unknown plugin names as a failed transaction.
  Fix: `scripts/patch-kiwi-dnf5.sh` removes that obsolete argument.
  Run after installing `python3-kiwi`, before `kiwi-ng system build`.
* AZL dnf5 does not accept `-v`. Use `--debugsolver` /
  `debuglevel=10` for verbose solver output.

```
Unknown argument "-v" for command "dnf5".
Offline repository download attempt 1 failed.
```

## Repository configuration

* Fedora repo required in KIWI runtime for Plymouth. KIWI's
  `<repository>` bootstraps with Azure Linux repos only by default.
  Plymouth packages are Fedora-supplied. Add Fedora release repo at
  `priority=50` in the `.kiwi` runtime definition (Azure Linux repos at
  `priority=10`). Test script:
  `scripts/test-installer-runtime-resolve.sh`.
* `priority=` vs `cost=` in `config.sh`'s `dnf5 download`: `priority=`
  is a hard shadow; `cost=` only tie-breaks identical NEVRAs. Use
  `--setopt=<repo>.cost=` matching the live kickstart. Mixing them
  caused `grub2-efi-x64-cdboot`'s AZL dependency to be unresolvable.
* Multilib i686/x86_64 conflict: `dnf5 download --alldeps` pulls i686
  alongside x86_64. Fix: `--arch=x86_64 --arch=noarch` (repeated flags;
  comma form fails with "Unsupported architecture").
* RPMFusion must be in `config.sh`'s `dnf5 download` repo list.
  `ffmpeg`/`gstreamer1-plugin-libav` require it.
* Global `--exclude=` drops from all repos including Fedora. Use
  per-repo `--setopt=<repo>.excludepkgs=`. See
  `anaconda-kickstart-patterns.md`.
* `grub2-tools-extra` belongs in `EXTRA_REPO_PKGS`, not `INSTALL_PKGS`.
  It is an Anaconda support package. Its AZL version hard-requires an
  exact-version `grub2-tools-minimal` that is excluded; exclude the AZL
  copy too so the complete Fedora GRUB family is selected.
* `nvme-cli` belongs in `EXTRA_REPO_PKGS`. Blivet requires it for any
  NVMe install disk. Details: `anaconda-nvme-cli-offline-repo.md`.

## Plymouth asset staging order

Stage theme files BEFORE calling `plymouth-set-default-theme`. If the
`azurelinux` theme directory does not exist when the selection command
runs, the build fails:

```
KiwiScriptFailed: config.sh failed with:
/usr/share/plymouth/themes/azurelinux/azurelinux.plymouth does not exist
```

Copy `.plymouth`, `.script`, logo PNG, and dot PNGs from the unpacked
asset archive into `/usr/share/plymouth/themes/azurelinux/` first.

## KIWI initramfs path

KIWI stores the boot initramfs at `/boot/x86_64/loader/initrd`, not at
`/images/pxeboot/initrd.img` (Lorax's path). Post-build verification
that uses the Lorax path fails:

```
xorriso : FAILURE : Cannot determine attributes of (ISO) source file
'/images/pxeboot/initrd.img' : No such file or directory
```

KIWI Result files still list `live_image: ...iso`. Assert the KIWI
loader path instead.

## grub_template.cfg and mediacheck

`mediacheck="true"` in `.kiwi` has no effect when `grub_template.cfg`
is provided. The custom template overrides KIWI's auto GRUB config.
Add a "Test this media" entry manually to `grub_template.cfg` with
`rd.live.check`. Also add `isomd5sum` to the KIWI package list.
`dracut-live` alone does not pull it. Azure Linux upstream's installer
ISO does not have a media check entry; this is a Fedora-ism carried on
purpose. See `installer-grub-test-media.md`.

## Bootstrap packages

`libselinux` and `libseccomp` must be explicit in
`<packages type="bootstrap">`. Bootstrap package Requires do not
declare these as runtime dependencies even though binaries link against
them. Without explicit entries, scriptlets fail with missing
`libseccomp.so.2` / `libselinux.so.1`.

## Workflow scripting pitfalls

* No apostrophes inside `bash -c '...'` single-quoted regions in the
  workflow. Comments like `# kiwi-ng's EFI-fat-image builder` close the
  outer single-quote early and silently corrupt the shell script.
* `@@PACKAGES@@` placeholder: comments must not contain the literal
  marker. See `anaconda-kickstart-patterns.md`.

## Diagnostic artifact permissions

`upload-artifact` with recursive glob fails on KIWI's root-owned EFI
directory. `installer-result/**` patterns make the uploader traverse
KIWI's image-root and fail with `EACCES` before publishing the logs.
Restrict artifact globs to top-level result files and explicitly named
log paths.

## Offline download reliability

The offline target repository download is the longest, most
network-dependent step. `config.sh` writes complete DNF output to an
internal log, prints the last 200 lines on failure, and retries up to
three times with short backoff. Permanent failures retain the actual DNF
diagnostic in the Actions log instead of only KIWI's generic
`config.sh failed` exception.

## Local build environment boundaries

* SELinux labeling boundary: KIWI invokes the target root's `setfiles`,
  but the host kernel validates each `security.selinux` xattr against
  the host's loaded policy. Some target policy types are unknown to the
  host policy, so `setfiles` fails. Known host-vs-target relabeling
  boundary (SELinux issue 437, KIWI issue 2192). GitHub Actions Docker
  (no host policy constraint) is the authoritative path for a
  release-quality, SELinux-labeled installer ISO. Do not weaken the
  hosted workflow to accommodate the local limitation.
* `/dev` bind-mount fails locally. KIWI cannot bind-mount `/dev` into
  the privileged container in this local environment. Use
  `scripts/test-installer-runtime-resolve.sh` (empty installroot +
  package download) to validate the package transaction without that
  constraint.
* Local validation rule: the local build can validate ISO construction
  and a QEMU guest installation. It cannot validate the installer
  runtime's final SELinux labels. Use the hosted build for the complete
  artifact; validate its downloaded artifact in QEMU.
* Root Podman needs `--cgroups=disabled` on this host; privileged
  Podman bind-mounted outputs can be root-owned and need ownership
  repair.

## What did not work

* Development Fedora container tags: replaced glibc/rpm mid-container.
  Switched to stable Fedora.
* mkksiso against the real downloaded AZL ISO: abandoned. KIWI-NG is
  the correct path.
* Image Customizer for disk images: needs `losetup -P`, confirmed broken
  on GitHub-hosted runners. Microsoft's own upstream CI uses self-hosted
  runners for this reason.
* syslinux `isohybrid --uefi` as a post-processing step (issue #18):
  it exits 1 on this ISO, "boot loader does not have an isolinux.bin
  hybrid signature". It only accepts an ISOLINUX El Torito loader;
  this ISO boots with GRUB2. Verified against the 2026.11.30
  installer ISO.

## Rufus and the hybrid MBR (issue #18)

The 2026.11.30 installer ISO's system area, read byte for byte:
MBR holds one protective entry (type 0xee, boot flag clear) and
nothing else. GPT holds `ISO9660` (starts at sector 64) and the
appended 31 MiB ESP. El Torito holds the GRUB2 loader and the UEFI
entry. So the image is a GPT hybrid for `dd`, but no MBR reader
(fdisk, Rufus) sees a bootable partition.

Fix: `gpt_hybrid_mbr="true"` on the `<type>` element. KIWI passes
`mbr_force_bootable=on` to xorriso (Fedora 45 ships KIWI 11.1.1;
the xorriso ISO path has honored the attribute since 10.2.6), and
the MBR gains a bootable entry (status 0x80, type 0x00) next to
the protective one. The GPT layout, the appended ESP and the
El Torito entries are unchanged in a local xorriso A/B build.
`scripts/check-iso-hybrid.sh` gates this in CI next to
`check-iso-esp.sh`.

That was only the first of two Rufus blockers. Rufus also enforces
DD mode when an ISO has a file over 4 GiB and its EFI GRUB cannot
read NTFS or exFAT: `LiveOS/squashfs.img` was 5,246,967,808 bytes,
and the shipped `grubx64.efi` lists fat, iso9660, ext2, xfs, f2fs
and hfsplus, no NTFS, no exFAT. A file that size cannot go on the
FAT32 stick ISO mode writes, and the NTFS fallback needs a GRUB
that can read NTFS.

The second blocker is not a compression problem. KIWI already
builds the squashfs with xz (`-comp xz -Xbcj x86 -b 1M` is the
KIWI default when `squashfscompression` is unset; lorax and
mkarchiso default to the same). The squashfs was big because of
what is in it: the full offline repo of RPMs and the offline
extras (dotnet tarball, Flatpak OSTree) that config.sh stages
into /opt, and RPM payloads are already xz-compressed, so no
squashfs compressor squeezes them further.

No mainstream distro puts an install payload that size inside
the squashfs. Ubuntu's desktop ISO is over 5 GB but splits it's
root into casper layers (Mantic: minimal 1,654 MB,
minimal.standard.live 777 MB, minimal.standard 413 MB, none over
4 GiB) and Ubuntu Server carries it's packages in pool/ on the
media. Fedora's installer ISOs carry Packages/ on the media next
to a small install.img. Arch's ISO is about 1 GB total. The rule
is boring: every single file under 4 GiB, payload on the media
as files, not inside the compressed root image.

So the payload moved. `build-installer-iso.yml` now runs KIWI as
a prepare/create split instead of `system build`. Between the
two, the workflow moves /opt/azl-offline-repo and
/opt/azl-offline-extras out of the root tree and tars them into
<root>/image/config-cdroot.tar, the staging path KIWI's create
step reads it's cdroot archive from (it copies a description's
config-cdroot.tar there during prepare; builder/live.py unpacks
it onto the media). The ISO now carries azl-offline-repo/ and
azl-offline-extras/ at it's root, each RPM and tarball a separate
file well under 4 GiB, and the squashfs holds only the install
environment. At boot, azl-offline-media.service (config.sh) links
/run/initramfs/live/azl-offline-repo and azl-offline-extras back
to /opt, so the kickstart repo line and %post blocks did not
change. `scripts/check-iso-hybrid.sh` now fails the build if any
single file in the ISO is over 4,294,967,295 bytes.

The live ISO (lorax) had the same protective-only MBR and no
other blocker: it's squashfs is 3,934,752,768 bytes. lorax has
no gpt_hybrid_mbr equivalent, so build-live-iso.yml runs
`scripts/set-iso-hybrid-mbr.sh` after livemedia-creator: it
writes the same 16-byte slot 2 entry xorriso writes for
mbr_force_bootable=on (verified byte for byte against the A/B
build above) and nothing else. A patched copy of the shipped
2026.11.30 live ISO differs from the original in exactly 4 bytes
and passes check-iso-hybrid.sh.

## Current state

First successful installer build: run `29625540225`. KIWI build is
stable. Config.sh patches applied via `scripts/patch-kiwi-dnf5.sh`.
Plymouth staging order correct. Kickstart templates render to filenames
matching `anaconda-launcher.sh`. `EXTRA_REPO_PKGS` covers Anaconda
support packages. `libselinux`/`libseccomp` explicit in bootstrap.
Installer ISO verified with static checks; QEMU boot confirmed Anaconda
TUI and interactive disk selection.

## Related

* `anaconda-kickstart-patterns.md`
* `live-iso-installer-parity.md`
* SELinux issue 437, KIWI issue 2192, KIWI security troubleshooting docs
