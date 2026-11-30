# Ventuno Q flash package: what the stock package actually does, and what is left

**Status:** written 2026-11-30 from a live inspection of ventunoq and a full parse of Arduino's stock flash package (Ubuntu build 20260729-248, the 6.5 GB tar.zst in `/data/arduino-images` on the board). This settles two of the three open questions in issue #43 and narrows the third. Nothing here was flashed. The board was read, never written: `sgdisk -p`, `lsblk`, `blkid`, the mounted system-boot partition, `dpkg -l`, and the stock package's own XML, extracted to `/data/azl-ci/edl-inspect` and read file by file.

The build side of the flashable set already landed in PR #44: `scripts/build-flash-image-arm.sh` assembles a 512 MiB system-boot image, the live rootfs as the writable image, and a two-entry rawprogram, and `build-flash-image-arm.yml` publishes the set with the release. What this document adds is the evidence under that script, a check that keeps the rawprogram honest, a firmware update path, and the inventory of Arduino's own board software with a packaging route for each piece.

## The board's GPT, measured

`sgdisk -p /dev/mmcblk0` on the shipping board, 2026-11-30: 71 partitions on a 59.3 GiB eMMC, sector size 512. p1 to p68 are the Qualcomm boot chain set (xbl_a/b, xbl_config, uefi_a/b, core_nhlos_a/b, dtb_a/b at 64 MiB each, tz, hyp, keymaster, devcfg, qupfw, cpucp, and the rest, mostly A/B). The three OS partitions:

- p69: GPT name `efi`, filesystem label `system-boot`, start sector 6031360, 1048576 sectors, 512 MiB, FAT32.
- p70: GPT name `persist`, filesystem label `persist`, start sector 7079936, 61440 sectors, 30 MiB, ext4.
- p71: GPT name `system`, filesystem label `writable`, start sector 7141376, 117180383 sectors, 55.9 GiB, ext4.

One naming trap worth writing down: the GPT partition names are `efi`, `persist`, and `system`. The names in the original issue, system-boot and writable, are the filesystem labels. The rawprogram labels in the stock package and in ours use the GPT names.

system-boot as mounted at `/boot/efi` carries exactly what the issue said ABL expects: `EFI/ubuntu/shimaa64.efi`, `grubaa64.efi`, `mmaa64.efi`, `BOOTAA64.CSV`, and a three-line `grub.cfg` that searches for the writable filesystem by UUID (`e5defb48-4df4-40fc-8f97-7d635b46fcb8`, which `blkid` confirms is p71) and hands off to `/boot/grub/grub.cfg` on the rootfs. `efibootmgr -v` shows one entry, Boot0000, pointing at `\EFI\ubuntu\shimaa64.efi` on partition 69. No devicetree directive anywhere: the firmware hands the kernel it's device tree, same as the live ISO census found in November.

## Which partitions base-image.img spans: settled

Arduino's `flash/rawprogram0.xml` programs the firmware set file by file (xbl.elf to xbl_a at sector 34, uefi.elf to uefi_a and uefi_b, dtb.bin to dtb_a and dtb_b, and so on for 70 entries), and then programs the OS as one entry at the end:

```
<program start_sector="6029312" size_in_KB="0" num_partition_sectors="0" filename="base-image.img" label="disk" ... />
```

Sector 6029312 is the start of p68 (MBR_RESERVED, 1 MiB). The file is 17,899,397,120 bytes, 34,959,760 sectors, so it ends at sector 40,989,071, inside p71. I extracted it and probed the partition offsets inside it:

- Offset 0 (p68): zeros, with the protective MBR signature at byte 510.
- Offset 1,048,576 (p69): a FAT32 boot sector, mkfs.fat signature, the system-boot contents.
- Offset 537,919,488 (p70): ext4 magic. The filesystem inside is labelled `persist` and is exactly 31,457,280 bytes, the full 30 MiB partition.
- Offset 569,376,768 (p71): ext4 magic. The filesystem inside is labelled `writable` and is 16,330,018,816 bytes (15.21 GiB), not the full 55.9 GiB partition. First boot grows it, the cloud-init pattern.

So the stock base image is one file that spans four partitions: MBR_RESERVED, system-boot, persist, and the first 15.21 GiB of writable. It is not a model to copy. Our set stays two files, one per OS partition, and persist is never written: a board that has run stock Ubuntu has a persist we have no business reformatting, and a board that has not does not need one from us to boot. The two-file shape in PR #44 stands, now with the stock geometry cross-checked two ways: the rawprogram start sectors in the stock package match the shipping board's GPT exactly (xbl_a at 34, dtb_a at 1572864, the disk entry at 6029312).

The rest of the stock package, for the record: `flash/` carries the two firehose programmers (prog_firehose_ddr.elf, 946,176 bytes; prog_firehose_lite.elf, 950,272 bytes), gpt_main/gpt_backup/gpt_both/gpt_empty for both LUNs, patch0.xml and patch1.xml (GPT header fixups only: last usable LBA, partition 71's size, CRCs), the firmware blobs, a 64 MiB dtb.bin that programs both dtb_a and dtb_b, and wipe_rawprogram files for PHY0 to PHY7. A second directory, `qcs8275-Monza_v1/`, carries the LUN1 set: rawprogram1.xml (the CDT and the LUN1 GPT), gpt binaries, patch1.xml, the Monza CDT, and a qdl binary. That qdl is a Mach-O arm64 executable: it is the macOS build. There is no Linux qdl in the package, no flash script, no README, and no license file anywhere in the tar. The only other file at the top level is a .gitignore whose whole content is `base-image.img`.

The Monza CDT deserves a line of it's own: `cdt_qcs8275-Monza.bin` is 24 bytes. It is a CDT header (magic `CDT`, version 1) with one small DDR parameter block, not a board configuration database in the usual multi-kilobyte sense. qcom-deb-images downloads the same file as `qcs8275-Monza_v1.zip` from CodeLinaro, per the findings doc's recipe read.

## How EDL is entered, and how Arduino's own procedure works

Arduino's official tutorial is `docs.arduino.cc/tutorials/ventuno-q/flash-image/` ("Flash a Linux image on VENTUNO Q"; Arduino staff point recovery cases at it in the forum). The procedure it documents:

1. Install Arduino Flasher CLI, 0.5.4 or later (earlier versions do not find the Ventuno Q image; Arduino staff confirmed this in the forum and shipped 0.5.4 for it).
2. `arduino-flasher-cli download ventunoq` fetches the stock image archive, or pass a local archive to the flash command.
3. Put the board in EDL mode by bridging the USB_BOOT pins (the JCTL header), then connect USB. The board enumerates as the Qualcomm 9008 device (`05c6:9008`, QDLoader).
4. `arduino-flasher-cli flash ventunoq` runs the flash. The tool embeds qdl and drives it (it's output reads "Flashing with qdl / Waiting for EDL device"). On a Linux host it needs root or udev rules for the 9008 device, and the qcserial kernel module can grab the device first and has to be unbound.

So EDL entry is a hardware strap, not a reboot target: USB_BOOT held at power-on, sampled once by the boot ROM. That matches the UNO Q's JCTL procedure in Arduino's docs and Qualcomm's own IQ-8275 EVK guide (force EDL, then `qdl --storage emmc prog_firehose_ddr.elf rawprogram*.xml patch*.xml` in shape; the EVK guide uses a DIP switch on that board and UFS storage, so only the shape carries over). The Arduino BugHopper debug probe can also drive the JCTL pins (USB_BOOT and PMIC_RESET are two of it's CBUS lines) for a no-jumper entry, per Arduino's forum staff, but as of the last forum posts there is no official tool release for that path. I did not test `adb reboot edl` or a systemd reboot target on the board: the stock system has adbd running, but no EDL reboot path is documented by Arduino, and testing one means rebooting the board into a mode it cannot leave without a power cycle and a jumper. Not a test to run uninvited.

For our set the flash command, once the board is in EDL, is the direct qdl form against the two files from the stock package we do not ship:

```
$ qdl --storage emmc prog_firehose_ddr.elf azurelinux-desktop-flash-rawprogram-arm.xml
```

run in a directory holding the two image files the rawprogram names, with prog_firehose_ddr.elf copied from Arduino's stock package. No patch file: the stock patches only fix up GPT headers, and we write no GPT.

## The rawprogram check

PR #44's rawprogram is correct today. Nothing stops a future edit from adding an entry, and the failure mode is a bricked board, so this change adds `scripts/check-flash-rawprogram-arm.sh` and runs it in `build-flash-image-arm.yml` between assembly and upload. The check parses the XML and fails unless: no elements other than program entries at all (an `<erase>` for persist would otherwise sail through, and qdl would run it), exactly two program entries, labels `efi` and `system` only, physical partition 0, 512 byte sectors, plain .img filenames, efi at sector 6031360 for exactly 1048576 sectors, system at sector 7141376 and ending no later than sector 124321758.

Tested on ventunoq, 2026-11-30: a rawprogram in our format passes. The stock rawprogram0.xml fails (70 entries). The stock rawprogram1.xml fails (CDT and GPT entries). A copy of ours with the system label changed to persist fails. A copy with an inflated sector count fails on the p71 overrun. A copy with an added `<erase>` entry for persist fails on the non-program element.

## Firmware: how the stock image gets it, and the update path into our RPMs

Two different things get called firmware on this board, and they update through different channels:

1. **Boot-chain firmware** (XBL, ABL/uefi, tz, hyp, DSP-adjacent boot images): the .elf and .mbn files in the stock flash package, written to p1 to p68 by rawprogram0.xml. Arduino publishes them only inside a new stock image archive. There is no package feed for them, and our flash set does not write those partitions, so a boot-chain firmware update stays Arduino's job through a stock reflash. That is a real limit and it is the same one the README already states.
2. **Runtime firmware** (the blobs the running kernel loads): on stock Ubuntu these come from packages. The measured set on the board, 2026-11-30:
   - `linux-firmware-dragonwing` 20261023 (Canonical's Ubuntu QCom IoT PPA, `ubuntu-qcom-iot/qcom-ppa`, noble): 632 files under `/usr/lib/firmware/updates`, including the whole `qcom/qcs8300` set (adsp.mbn, cdsp0.mbn, gpdsp0.mbn and their .jsn files), ath11k and qca Wi-Fi/Bluetooth, and video. The `updates` directory is the point: Ubuntu's kernel firmware search checks it ahead of `/usr/lib/firmware`, so this package overlays the base firmware without replacing files.
   - `linux-firmware-qualcomm-graphics`, `-misc`, `-wireless` 20240318 (Ubuntu noble proper): the older base set.
   - The kernel package itself (`linux-image-6.8.0-1090-qcom`) carries the device tree blobs; not firmware we need, since our image runs the Azure kernel.

Our ARM image today gets it's runtime firmware from Fedora instead: qcom-firmware 20261019-1.fc45 (forced over Azure's snapshot by the stage 1 work), plus hexagon-dsp-binaries-arduino-monza. That set is verified in-image, and it is not the same set: the Dragonwing package is three days newer at inspection time and carries the qcs8300 DSP set under `updates` with names and versions that track what the stock system runs. When Qualcomm ships a firmware fix for this board, it lands in the Dragonwing PPA. Fedora gets it when Fedora's linux-firmware catches up, on Fedora's schedule.

The plan, which is the fallback I named when this was scoped (pull the updated firmware from Ubuntu and repackage it during assembly), implemented in this change:

- `linux-firmware-dragonwing` joins the stage 5 repack pipeline's tracked set, pointing at the Dragonwing PPA index the detect job already downloads. A spec at `packaging/linux-firmware-dragonwing/` repacks the deb payload to the same `/usr/lib/firmware/updates` path the deb uses. It owns no file that Fedora's qcom-firmware owns, so the two install side by side, and the `qcom-fastrpc` spec's existing Requires (`linux-firmware-dragonwing or qcom-firmware`) can finally name a package we publish.
- Detect compares the deb version (20261023 today) and the spec hash against the published repo, the same as the other four repacks, so a PPA firmware drop rebuilds the RPM on the next publish run with no manual step.
- Sequencing, deliberately: this change does not add the package to the ARM image's package list. The RPM has to exist in the Pages repo first, or the next ARM build's solve fails on a name nothing provides. Adding it to `scripts/make-arm-ks.py` is a one-line follow-up once the pipeline has published it once.
- One open check for Phase 1: whether the Azure kernel's firmware loader searches `/usr/lib/firmware/updates` the way Ubuntu's does. The stock kernel config shows the standard loader with no compiled-in path, and Ubuntu finds `updates` through the loader's default search list; the Azure kernel needs the same confirmed on the board, with a DSP firmware load as the test. If it does not search `updates`, the spec moves the payload to `/usr/lib/firmware` proper and takes the file-conflict question with Fedora's set instead. Either way the repack is the delivery vehicle; only the install path is in question.

Tested on ventunoq, 2026-11-30: the current deb (linux-firmware-dragonwing_20261023_arm64.deb, 56,988,760 bytes from the PPA) run through the pipeline's own steps (dpkg-deb -x, the spec with the pipeline's Version/Release/Provides stamps, rpmbuild inside the Fedora 45 container) produces `linux-firmware-dragonwing-20261023-1.azl.noarch.rpm`. `rpm -qpl` lists 428 entries; the qcs8300 DSP set is in it, and the Provides carry the deb-version and spec-hash stamps detect reads back.

Licensing, stated plainly: the deb's copyright file marks the QCS8300 firmware `License: Qualcomm-Technologies-Inc.-Proprietary`, "Confidential and Proprietary - Qualcomm Technologies, Inc. All Rights Reserved." It grants no redistribution right on it's face. Three things sit next to that: Canonical distributes the deb publicly from a Launchpad PPA; Arduino's stock image ships the same blobs; and the upstream linux-firmware tree carries a large part of the Qualcomm set under LICENSE.qcom, which does grant binary redistribution for use with Qualcomm chipsets, with the license text included. The firehose programmers and the CDT are in the same posture: Qualcomm binaries, publicly distributed by Arduino inside the stock archive and by Qualcomm through qcom-deb-images and CodeLinaro, with no license file in the package. My read: repacking the publicly distributed deb for use on the board it targets is the same act Canonical and Arduino already perform, and the spec installs the copyright file as the license text so the terms travel with the blobs. But the copyright text does not say that, and I am not going to pretend it does. The conservative shape, which the flash set already uses for the firehose and CDT, is source-at-flash-time: the user gets those two files from Arduino's stock package, and we ship none of them. If that standard is applied to firmware too, the repack pipeline still does the work, but nothing publishes before the decision: detect skips the package until the repository variable DRAGONWING_FIRMWARE_REPACK is set to "true". That decision is flagged in issue #43, not buried here.

## Arduino's preinstalled board software: inventory and routes

Measured with `dpkg -l` and `apt-cache depends` on the board, 2026-11-30. The metapackage `arduino-ventunoq` 0.4.0 names the core set: adbd, arduino-app-cli, arduino-router, arduino-app-lab, arduino-cli, arduino-cloud-connector, arduino-ventunoq-config, arduino-linux-config, all from Arduino's own apt repo (`apt-repo.arduino.cc`, stable). The default user account and it's setup are excluded on purpose: nothing below carries a user, a password, or first-boot account state over.

- **arduino-app-lab 0.12.0**: Arduino App Lab, the board's app environment (sketches, Python apps, AI models). Route: Repack from the Arduino repo, with a dependency problem to solve first: it needs libwebkit2gtk-4.1-0, which neither the Azure nor the Fedora repos in the image carry under that name. Spec work plus a dependency map, not a blind repack.
- **arduino-app-cli 0.14.1**: App CLI daemon, arduino-app-cli.service. Route: Repack. Depends on arduino-router and needrestart; needrestart has no Fedora equivalent in the image, so the unit's restart hooks need review in the spec.
- **arduino-router 0.11.0**: Router between App Lab and the MCU (arduino-router.service, plus arduino-router-serial.service proxying the monitor to /dev/ttyGS0). Route: Repack. Depends only on socat. The simplest of the set and the right first spec.
- **arduino-cli 1.5.1**: Arduino CLI, the board and sketch toolchain. Route: Two routes: repack the deb, or package the upstream release (arduino-cli is open source, Go, with official Linux arm64 builds). I lean towards the upstream build for this one, since it is the only piece with a real upstream release cadence of it's own. The Zephyr core and the STM32H5 bootloader flow ride on it (arduino-burn-bootloader-ventunoq.service comes from the config package below).
- **arduino-cloud-connector 0.1.2**: Arduino IoT Cloud connector, arduino-cloud-connector.service. Route: Repack. Depends on ca-certificates and needrestart, same needrestart note as app-cli.
- **arduino-ventunoq-config 0.4.1**: Board configuration: the bootloader burn unit, the avahi serial unit, FastRPC wiring. Route: Repack, and read the payload file by file first. It Depends on qcom-fastrpc1, which our qcom-fastrpc repack already replaces.
- **arduino-linux-config 0.3.0**: Media carrier configuration tool. Route: Repack. Depends on device-tree-compiler, which Fedora carries.
- **adbd 34.0.5-12arduino7, with android-libbase, android-libcutils, android-liblog (and android-libboringssl from the repo)**: Android Debug Bridge daemon, adbd.service. Route: Repack as a set; the android-lib* support packages come with it. Whether the image wants adbd at all is a product call: stock ships it on, our live image's threat model may not. Flagged, not decided here.
- **arduino-desktop-customization 1.0.0**: Desktop branding and a Mir/sway demo stack. Route: Skip. Not board function; the image has it's own desktop.
- **dragonwing-defaults 1.1.6**: Qualcomm board defaults from the Dragonwing feed. Route: Skip as a package; mine it for individual config files if Phase 1 shows a gap. It Depends on linux-image-qcom and ubuntu-release-upgrader-core, neither of which belongs in our image.
- **qairt-libs, qairt-tools, qairt-headers, qairt-dsp-binaries 2.49.0 (Dragonwing PPA)**: Qualcomm AI Runtime (QAIRT) SDK for the NPU. Route: Repack candidate, after the core set. Proprietary, large, and it Depends on qcom-fastrpc1, which our repack satisfies by name mapping in the spec, the way alsa-conf-qcom's Requires was fixed.
- **gstreamer1.0-plugins-qcom-good, libgstreamer-qcom 1.24.2-qc (Ubuntu noble)**: Qualcomm camera and video GStreamer elements. Route: Open. Fedora's GStreamer is a different build; whether the qcom elements can repack against it is untested. Phase 1's camera and video census decides whether it matters.
- **qrtr-tools, qcom-fastrpc1, qcom-libdmabufheap, alsa-conf-qcom, alsa-ucm-conf fork**: Qualcomm userspace the enablement work already covers. Route: Done: the first four are project repacks in the pipeline. The alsa-ucm-conf fork stays out; our alsa-conf-qcom carries the gertrude profile the fork existed for.
- **gpiod, libgpiod (Ubuntu noble)**: GPIO command line tools. Route: No work: Fedora carries gpiod and libgpiod natively.

The mechanism for every repack above is the one stage 5 already built: a hand-written spec under `packaging/<name>/`, a line in the pipeline's tracked set, and detect rebuilds it when the Arduino repo's version moves. The order I would do them: arduino-router first (one dependency, carries the MCU bridge), then ventunoq-config and linux-config (small, board-specific), then app-cli and cloud-connector (needrestart review), then arduino-cli, then App Lab last, because it's dependency problem is the only real one in the set. Each spec is a separate change, tested the way the firmware spec was tested here: the pipeline's own build steps, on the board, against the live deb.

## What is still open

1. An actual flash. Everything above is read-only evidence and build-side testing. Flashing the set to a board, and the Phase 1 live-boot census that gates it, still need a board window and a board nobody minds reflashing if the first attempt goes wrong.
2. The firmware loader's search path on the Azure kernel (the `updates` question above), settled by the same Phase 1 boot.
3. The redistribution decision for the Dragonwing firmware, and by extension the standing answer for the firehose and CDT: today both are source-at-flash-time from Arduino's stock package, and the issue keeps the question open until there is a reason to close it.
4. The Arduino stack specs, in the order above.

## The official Debian image, compared

Arduino also ships a Debian 13 (trixie) image for the board, build 20261109-806 (Beta on the downloads page), from the official index at downloads.arduino.cc/debian-im/Stable/info.json. Downloaded to /data/arduino-images on the board, sha256 verified against the index (167e75dd34a6a81e2e710d14858269a7b1d298a0d8cc115228fee9d346f2dfb1), extracted and compared 2026-11-30.

- Different GPT: the Debian rawprogram0 starts xbl_a at sector 131072, persist at 3145872, efi at 3207312, rootfs at 4255888. The two official images repartition differently; our set targets the Ubuntu layout measured on this board.
- Two payload files: disk-sdcard.img1 (512,000,000 bytes, EFI) and disk-sdcard.img2 (16,473,482,000 bytes, rootfs with num_partition_sectors 0), against Ubuntu's single base-image.img span.
- The ESP is systemd-boot, not shim and grub: systemd-bootaa64.efi, loader/entries Boot Loader Specification entries, kernel and initrd under a machine-id directory, a full vendor dtb tree under /dtb. Kernel 7.2.11-arduino1+ (Arduino-built) against Ubuntu's 6.8.0-1090-qcom. The loader entry names no devicetree on either image.
- Firehose builds differ per image: Debian prog_firehose_ddr.elf sha256 b016c64c5858d872a947bb365379d95a79fbdb0ef5cf02060f439cef524879f1 (950,272 bytes); Ubuntu's is 988460433a60d48891f56dccf2a17556dd57597c188546f46fd6ad920c6df977 (946,176 bytes). The CDT is byte-identical in both: ec677693c0858069610d7645f812ecabe5616049be9e01c3a04ffa4d7ba43020.
- The Arduino stack is identical across both images, same versions, same apt-repo.arduino.cc stable feed: app-lab 0.12.0, app-cli 0.14.1, cli 1.5.1, router 0.11.0, cloud-connector 0.1.2, ventunoq-config 0.4.1, linux-config 0.3.0, metapackage 0.4.0, adbd 34.0.5-12arduino7.
- Firmware comes from different packaging: Debian uses firmware-qcom-dsp 0~20261019 and firmware-qcom-soc 20260916 (Qualcomm QLI feed, deb.debusine.qualcomm.com, plus backports) and hexagon-dsp-binaries-arduino-monza 0~20261019, with only a small qca set under /usr/lib/firmware/updates. The 20261019 DSP date matches Fedora's qcom-firmware in our ARM image. The Debian packages are a second source for the same blobs behind the Dragonwing deb.

## Build and board test, 2026-11-30

The branch was built in Actions and the products tested on the board.

- Build live ISO (ARM64 test) run 46380453345: success in 22m14s. Artifacts azurelinux-desktop-live-iso-arm (3,225,049,272 bytes) and azurelinux-desktop-live-squashfs-arm (3,047,514,250 bytes).
- Build flashable image (ARM64) run 46383822675, assembled from run 46380453345: success in 4m19s, including the new validator step. Artifacts: azurelinux-desktop-flash-system-boot-arm (536,871,114 bytes), azurelinux-desktop-flash-writable-arm (17,181,966,644 bytes zipped), azurelinux-desktop-flash-rawprogram-arm (1,253 bytes).
- The set was pulled to /data/azl-ci/i43-flashbuild on the board. The validator passes the produced rawprogram. The system-boot image carries EFI/ubuntu/shimaa64.efi, grubaa64.efi, mmaa64.efi and grub.cfg, the layout ABL expects.
- The writable image is ext4 (label Anaconda), Azure Linux 4.0, kernel 6.18.64-1.1.azl4.aarch64. /usr/lib/firmware/qcom/qcs8300 holds the DSP set from the Fedora-side packages, and /usr/lib/firmware/updates exists and is empty: the overlay slot the Dragonwing repack targets is present and unowned.
- systemd-nspawn --image ran the writable image natively on the board and executed a command inside it (cat /etc/os-release), exit 0. The rootfs starts and runs as a container. A full boot under the board's own boot chain is the Phase 1 census, still open.
- Nothing was flashed. The board's eMMC was not written.
