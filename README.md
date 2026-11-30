# Azure Linux Desktop Proof of Concept

<img width="986" height="745" alt="dock" src="https://github.com/user-attachments/assets/05040746-9a9f-4a0f-9fb5-d5cd4c826bf8" /><img width="1356" height="927" alt="appgrid" src="https://github.com/user-attachments/assets/862ac238-4f3b-419c-91f3-85d28ca2fbe4" />


## What this is

This puts a real GNOME desktop on top of Microsoft's [Azure Linux 4.0](https://github.com/microsoft/azurelinux).

**This is not officially supported by Microsoft, Azure, GitHub, or Fedora. This is a personal project, a proof of concept, an experiment only.**

This is a follow-up to [Azure Linux Desktop: a Build 2026 mashup of wslc, WinUI Reactor, and Azure Linux 4.0](https://www.boxofcables.dev/azure-linux-desktop-a-build-2026-mashup-of-wslc-winui-reactor-and-azure-linux-4-0/), the original concept, which ran the same basic idea as a themed session inside wslc, inside a .NET app, on Windows.

This is a side project, explored for fun. **It is not affiliated with, sponsored by, or endorsed by Microsoft, the Fedora Project, Red Hat, the GNOME Foundation, or GitHub.** The package mixing required to accomplish this *will likely result in broken dependencies*. Be prepared to handle that. The kernel driver selection is tailored for my hardware. 

**Do not run this in production.** That's why live ISOs and VM images are available for you to explore. An installer ISO is available if you dare to install on bare metal, but only on a machine you can sacrifice, do not install this as your daily driver. Some basic testing is done on the outgoing images. A minimal 'canary' container is built to test the repo mixing and do a handful of tasks, that's it.

Third-party scripts/RPM packages are very likely to get confused by the repo mixing here. I strongly encourage using [Flatpak](https://flatpak.org/) for desktop applications. Flatpak is configured on installs with Flathub added and tested in the minimal 'canary' container.

**x86_64 is the primary target.** The live ISO, installer ISO, and disk images target Intel-class machines: chipset, GPU, and audio paths that show up on typical Intel laptops and desktops are what get exercised. Out-of-tree desktop drivers this repo publishes cover some x86_64 gaps Azure's stock kernel leaves open: USB HID/storage, Intel Wi-Fi, ALSA HDA/USB audio, Bluetooth, UVC cameras, ThinkPad ACPI, USB Type-C/UCSI, and PS/2 mouse (`psmouse`) for hypervisors that still default to PS/2.

**aarch64 ships as a preview.** A live ISO for the Arduino Ventuno Q (Qualcomm QCS8275) builds from the same kickstart, with the board's hardware enablement included: the firmware family, the sound modules, a compiled device tree, and the FastRPC and QRTR userspace the DSPs need. There is no aarch64 installer ISO, and the ARM image has not had its live-boot census on the board yet. Treat it as a preview. See [`findings/ventunoq-arm-hardware-enablement.md`](findings/ventunoq-arm-hardware-enablement.md).

If you need another driver for real hardware, [open an issue](https://github.com/sirredbeard/azurelinux-desktop/issues) and I'll do my best.

## What's included

### Base

* [Azure Linux](https://github.com/microsoft/AzureLinux) 4.0 base

### Desktop Environment

* [GNOME](https://www.gnome.org/) 51 from [Fedora](https://fedoraproject.org/) 45
* [Copilot](https://github.com/sirredbeard/copilot-desktop-gtk) (unofficial Microsoft Copilot GTK Flatpak)

### Web and Email

* [Microsoft Edge Canary](https://explore.microsoft.com/en-us/edge) (default web browser)
* [GNOME Evolution](https://help.gnome.org/evolution/mail-account-manage-microsoft-exchange.html) with Exchange support (default email client)

### Developer Tools

* [Microsoft VS Code Insiders](https://code.visualstudio.com/insiders/)
* [GitHub CLI](https://github.com/cli/cli)
* [GitHub Copilot CLI](https://github.com/github/copilot-cli)
* [GitHub Copilot App](https://github.com/github/app)
* [GitHub Desktop](https://github.com/shiftkey/desktop)
* [PowerShell](https://learn.microsoft.com/en-us/powershell/scripting/install/linux-overview?view=powershell-7.6) (default shell)
* [Azure CLI](https://learn.microsoft.com/en-us/cli/azure/install-azure-cli-linux?view=azure-cli-latest&pivots=dnf)
* [Edit](https://github.com/microsoft/edit) (default terminal editor)
* [.NET 11 Runtime and SDK](https://dotnet.microsoft.com/en-us/download/dotnet/11.0)

### Also Included

* Dark mode enabled by default
* GNOME utilities (audio player, video player, document viewer, screenshot utility, weather, text editor)
* Custom Azure Linux Plymouth boot theme
* Linux firmware, bluez, fwupd, upower, media codecs, and common fonts
* [Flatpak](https://flatpak.org/) configured with [Flathub](https://flathub.org/)
* Desktop hardware kernel modules

## Why does this exist

[Azure Linux](https://github.com/microsoft/azurelinux) is server and cloud-native by design, and [Fedora](https://fedoraproject.org/) always gets the latest GNOME. Azure Linux 4.0's userland turns out to be close enough to Fedora that a real, current GNOME desktop sourced from Fedora can be layered on top of it with the right repo priority setup.

The result: GNOME, Copilot, PowerShell, Visual Studio Code Insiders, Microsoft Edge Canary, GitHub CLI, GitHub Desktop, GitHub Copilot (GUI and CLI), .NET, and Azure CLI, all running on Azure Linux 4.0's actual base.

### Where the packages actually come from

The base is Azure Linux. Kernel, systemd, NetworkManager, bluez, fwupd-efi, linux-firmware, coreutils, util-linux, cryptsetup, and the rest of the system layer all resolve to Azure Linux. `glibc` has to come from Fedora 45 because `gtk4` needs newer symbol versioning than Azure Linux 4.0's glibc ships right now. A few other packages (`wpa_supplicant`, `fwupd`, `fuse3`) must come from Fedora. `fwupd-efi` stays on Azure Linux.

Current package-by-package listings are in [`findings/live-package-list.txt`](findings/live-package-list.txt) and [`findings/installer-package-list.txt`](findings/installer-package-list.txt). Successful live and installer ISO builds on Actions refresh those files automatically.

Microsoft and GitHub products are not version-pinned. Each build pulls whatever is current from the Microsoft yum repos (PowerShell, Azure CLI, VS Code Insiders, Edge Canary), the GitHub CLI repo, the GitHub Desktop Linux fork, and GitHub Releases for Copilot GUI/CLI and `microsoft/edit`. .NET 11 is not on the yum feeds yet, so SDK tarball builds are side-loaded. Microsoft Copilot is installed using Flatpak.

## How it's built

There are two separate ISOs/images here, built two different ways:

**The live ISO/VM images** (`kickstart/azurelinux-desktop-live.ks`) is what you boot to try the desktop without touching a disk. It's fed to [`lorax`](https://github.com/weldr/lorax) and `livemedia-creator --no-virt`, which runs a real `anaconda --dirinstall` package install against Azure Linux's own repos plus a pinned Fedora 45 repo for GNOME and everything GNOME needs, then squashes the result into a live-bootable ISO and VM image. Lorax is built specifically for producing live media. The build runs on GitHub Actions ([`.github/workflows/release.yml`](.github/workflows/release.yml)) from a clean runner every time.

**The installer ISO** (`kiwi/`) is what you boot to actually install the desktop to a disk. This one is built with [KIWI-NG](https://github.com/OSInside/kiwi), because that's what Microsoft's own real Azure Linux 4.0 installer ISO is built with. I looked at `microsoft/azurelinux`'s own `base/images/vm-iso-installer/` directory and copied its approach: a `.kiwi` image description bootstraps a minimal live-boot environment (just enough to run a text-mode Anaconda, nothing desktop-related), `config.sh` downloads every real target package plus dependencies into an offline repo baked onto the ISO, and a kickstart template gets its package list filled in from that same list at build time. The kickstart installs entirely offline, no network needed at install time, same as the real thing. What's different from upstream is the package list itself (the full GNOME + Microsoft/GitHub stack instead of Azure Linux's minimal cloud base) and the extra network fetches for GitHub Copilot, edit, etc. Account setup is interactive, matching Azure Linux's installer templates. The build runs on GitHub Actions too ([`.github/workflows/release.yml`](.github/workflows/release.yml)), same clean-runner-every-time approach.

**The live ISO and VM disk images** (qcow2/VHDX/VDI/VMDK) skip the install step entirely and boot straight to a desktop. They all come from the same `azurelinux-desktop-live.ks` kickstart as the live ISO, but run through `livemedia-creator --make-disk` instead of `--make-iso`, so the disk-image variant enables one extra thing the ISO doesn't need: `azl-growroot.service`, a small oneshot unit (`cloud-utils-growpart` + `xfs_growfs`) that grows the root partition/filesystem to fill whatever size the disk gets resized to after the anaconda install finishes, since Anaconda only sizes the partition to the small disk it's given at install time. `build-disk-image` (driven by [`release.yml`](.github/workflows/release.yml)) runs the anaconda install and produces the base qcow2; three independent jobs (`build-vhdx`, `build-vdi`, `build-vmdk`) each take that qcow2 and run a single `qemu-img convert` to produce the other three formats. I have not tested the VM images in all the various hypervisors, let me know how it goes.

**The aarch64 live ISO** is the same live kickstart passed through [`scripts/make-arm-ks.py`](scripts/make-arm-ks.py), which swaps in the aarch64 repos and EFI packages, drops the x86_64-only packages, and neutralizes the x86_64 side-loads. It builds in [`.github/workflows/build-live-iso-arm-test.yml`](.github/workflows/build-live-iso-arm-test.yml), and the squashfs it produces is the rootfs the systemd-nspawn sanity boot runs. The Ventuno Q pieces ride along in the image, and the sound modules publish through the same GitHub Pages kmod repo as the x86_64 set.

**The Ventuno Q flashable set** is how the aarch64 build gets installed on the board, since there is no installer ISO for it. **Warning: the Ventuno Q flashable set is a preview. It has not completed QA. Flashing it can brick your Ventuno Q. Use at your own risk.** [`scripts/build-flash-image-arm.sh`](scripts/build-flash-image-arm.sh) assembles three files from the live build: `azurelinux-desktop-flash-system-boot-arm.img`, a 512 MiB FAT image carrying the EFI/ubuntu boot layout the board's firmware loads shim and grub from; `azurelinux-desktop-flash-writable-arm.img`, the live image's rootfs as an ext4 partition image; and `azurelinux-desktop-flash-rawprogram-arm.xml`, which programs those two partitions and nothing else. Assembly runs in [`.github/workflows/build-flash-image-arm.yml`](.github/workflows/build-flash-image-arm.yml), the set publishes with the release next to the ISOs, and `scripts/Get-AzureLinuxDesktop.ps1 -Flashable` downloads and verifies it. Flashing is the Qualcomm EDL path the stock Arduino image uses: put the board in EDL mode, then run qdl with the firehose programmer and the CDT from Arduino's stock package and this rawprogram file. The GPT geometry in the rawprogram comes from the shipping board; before flashing a different board, compare its GPT (`sgdisk -p` on the eMMC) against the rawprogram's start sectors, since a firmware revision could in principle move them. Two limits to know: the firmware partitions, the GPT, and persist are not in the package, so a board that needs firmware recovery needs Arduino's stock package; and as of this writing the set has not been flashed to a board yet. The rootfs it carries is the one the systemd-nspawn sanity boot runs.

## How it's tested

Fast checks first. Real boots and metal last. GitHub-hosted runners build and publish artifacts.

1. **Local package resolve.** Before spending an ISO build,
   [`scripts/podman-test-azl4-fedora.sh`](scripts/podman-test-azl4-fedora.sh)
   resolves and installroots the live kickstart package set with the real
   repo costs and excludes. Initial packaging conflicts die here.
2. **Local repo-policy check.**
   [`scripts/test-container-repos.sh`](scripts/test-container-repos.sh)
   resolves the live and installer inputs through the same repository
   policy and checks that pinned packages still come from the side the
   kickstart intends.
3. **Canary container (CI).** A small OCI image,
   [`ghcr.io/sirredbeard/azurelinux-desktop/canary`](https://github.com/sirredbeard/azurelinux-desktop/pkgs/container/azurelinux-desktop%2Fcanary),
   is built from the same repo priority rules, project RPMs, and
   side-loads as the images (including .NET 11 and vendor tools). It is
   not a desktop. No GNOME, no GDM. The release workflow builds it, and
   [`release.yml`](.github/workflows/release.yml) builds and tests it on every full
   release, and on a manual canary-only dispatch.
   [`scripts/test-canary-container.sh`](scripts/test-canary-container.sh)
   runs inside the published image: `dnf` update/upgrade, Azure Linux and
   Fedora origin checks, project tool versions, the preinstalled Microsoft
   Copilot Flatpak plus Pages remote reachability, and a couple of sample
   Flatpaks from Flathub.
4. **Filesystem checks on built media.** After an ISO or disk image
   lands, the validate helpers under [`scripts/`](scripts/) inspect layout,
   boot files, and package snapshots without needing a full GUI session.
5. **Local QEMU boots.** Release artifacts are booted here with real UEFI
   (OVMF) and KVM when available.
   [`scripts/qemu-test-live-iso.sh`](scripts/qemu-test-live-iso.sh) and
   [`scripts/qemu-test-install-iso.sh`](scripts/qemu-test-install-iso.sh)
   open a GTK window for manual desktop and installer QA.
   [`scripts/qemu-test-disk-image.sh`](scripts/qemu-test-disk-image.sh) and
   [`scripts/test-boot-smoke.sh`](scripts/test-boot-smoke.sh) cover the
   qcow2 path headless or with a window. Bluetooth USB passthrough has
   been exercised in QEMU with a real headset.
6. **Bare metal.** Nested dual-boot install on real hardware is used for
   Wi-Fi, Bluetooth, and other laptop drivers. Those paths need the
   project modules described under
   [Desktop hardware modules (x86_64)](#desktop-hardware-modules-x86_64).
   Notes live in [`findings/`](findings/). On ThinkPad-class hardware,
   Wi-Fi and `thinkpad_acpi` are the usual pass path; Bluetooth can still
   hit HCI USB timeouts even with the project bluetooth kmod (see
   [`findings/bluetooth-hci-timeout-thinkpad.md`](findings/bluetooth-hci-timeout-thinkpad.md)).

## What else

I recorded findings, lessons learned, and the gotchas I hit in
[`findings/`](findings/). Read those notes yourself, or point an LLM at them.

All [scripts](scripts/), [kickstart files](kickstart/), and
[KIWI / installer config](kiwi/) live in this repo.

### Desktop hardware modules

Azure Linux 4.0 turns several desktop drivers off in the stock cloud kernel. Fine for many VMs. Rough on a laptop: no USB keyboard/mouse path, a USB stick cannot present the live or installer root, Intel Wi-Fi never binds, ALSA/HDA never loads, Bluetooth has no kernel stack, UVC cameras stay dark, ThinkPad platform keys/LEDs need `thinkpad_acpi`. aarch64 already has more of this in-tree. On x86_64, `cfg80211`/`mac80211` and parts of media/videobuf2 stay as modules; `CONFIG_WLAN`, `CONFIG_SOUND`, `CONFIG_BT`, `CONFIG_MEDIA_USB_SUPPORT`, and `CONFIG_THINKPAD_ACPI` are what this project builds out of tree. USB HID, USB storage/UAS, and Type-C/UCSI are stock now (issue #14).

This project builds out-of-tree modules against each exact Azure `kernel-devel` release and publishes a small DNF repo hosted by [GitHub Pages](https://sirredbeard.github.io/azurelinux-desktop/repo/):

* `azurelinux-desktop-usbhid-kmod` - conf-only: dracut and
  modules-load drop-ins for the stock `usbhid.ko`
  (`CONFIG_USB_HID=m` upstream since microsoft/azurelinux#18076)
* `azurelinux-desktop-psmouse-kmod` - `psmouse.ko` plus Synaptics RMI4
  SMBus (`rmi_core.ko`, `rmi_smbus.ko`) for ThinkPad two-finger scroll;
  also ships `i2c-piix4.ko`/`i2c-smbus.ko`, the SMBus host controller
  AMD (and legacy Intel PIIX4) chipsets need for that same handoff -
  stock AZL already builds Intel's `i2c-i801` in-tree, this is its AMD
  counterpart; also covers GNOME Boxes PS/2 defaults
* `azurelinux-desktop-storage-kmod` - conf-only: dracut drop-ins for
  the stock `usb-storage.ko` and `uas.ko` (`CONFIG_USB_STORAGE=m` and
  `CONFIG_USB_UAS=m` upstream since microsoft/azurelinux#18287;
  replaces `azurelinux-desktop-usb-storage-kmod`; NVMe/ext4/dm stay stock)
* `azurelinux-desktop-intel-kmod` - Intel Wi-Fi (`iwlwifi` + mvm/dvm/mld);
  replaces `azurelinux-desktop-iwlwifi-kmod`. GPU (`i915`/`xe`) stays in
  stock `kernel-modules`; HDA/BT stay in the sound/bluetooth kmods
* `azurelinux-desktop-sound-kmod` - ALSA core, Intel HDA, common
  codecs, USB audio
* `azurelinux-desktop-bluetooth-kmod` - Bluetooth core + `btusb` and
  Intel/Realtek/Broadcom/MediaTek helpers
* `azurelinux-desktop-uvc-kmod` - `uvcvideo.ko`
* `azurelinux-desktop-acpi-battery-kmod` - `battery.ko`, the
  `CONFIG_ACPI_BATTERY` battery-hook subsystem stock AZL leaves off.
  Required by `thinkpad-kmod`, `dell-kmod`, `asus-kmod`, `huawei-kmod`,
  `system76-kmod`, `samsung-kmod`, and `fujitsu-kmod`'s platform
  drivers, which all call `battery_hook_register()`
* `azurelinux-desktop-thinkpad-kmod` - `thinkpad_acpi.ko` (+
  privacy-screen, `hid-lenovo`, USB WWAN/tether helpers), plus
  `ideapad-laptop.ko` and `ymc.ko` (Lenovo Yoga tablet-mode switch) for
  IdeaPad/Yoga models. Recommends
  `azurelinux-desktop-hid-multitouch-kmod` for ThinkPad models with a
  HID-over-I2C Precision Touchpad
* `azurelinux-desktop-dell-kmod` - `dell-laptop.ko` (Dell laptop
  platform keys/rfkill/backlight)
* `azurelinux-desktop-asus-kmod` - `asus-wmi.ko`, `asus-nb-wmi.ko`
  (ASUS laptop platform keys/rfkill/backlight)
* `azurelinux-desktop-huawei-kmod` - `huawei-wmi.ko` (Huawei MateBook
  hotkeys, fn-lock, mic-mute LED)
* `azurelinux-desktop-system76-kmod` - `system76_acpi.ko` (System76
  laptop Fn keys, keyboard backlight, airplane-mode LED)
* `azurelinux-desktop-samsung-kmod` - `samsung-laptop.ko` (Samsung
  laptop function keys, wireless LED, backlight)
* `azurelinux-desktop-fujitsu-kmod` - `fujitsu-laptop.ko` (Fujitsu
  Lifebook hotkeys and backlight)
* `azurelinux-desktop-hid-multitouch-kmod` - `hid-multitouch.ko`, the
  generic Windows Precision Touchpad/multitouch HID driver used by some
  modern ThinkPad and other laptop trackpads/touchscreens over i2c-hid,
  instead of the Synaptics RMI4 SMBus path in `psmouse-kmod`
* `azurelinux-desktop-touchpad-kmod` - `rmi_core.ko`, `rmi_i2c.ko`
  (Synaptics RMI4 over plain I2C), `elan_i2c.ko` (native ELAN I2C
  touchpad), common on Dell/HP/ASUS/Acer and some ThinkPads that don't
  wire the touchpad to PS/2 or SMBus
* `azurelinux-desktop-logitech-kmod` - `hid-logitech-dj.ko`,
  `hid-logitech-hidpp.ko` for the Logitech Unifying receiver and HID++
  wireless/Bluetooth mice and keyboards (MX series and similar)
* `azurelinux-desktop-hid-quirks-kmod` - `hid-asus.ko` (extra keys,
  keyboard backlight, touchpad quirks on ASUS laptops), `hid-elan.ko`
  (ELAN touchpads presenting over USB/HID rather than native I2C)
* `azurelinux-desktop-tablet-kmod` - `wacom.ko` (Wacom Intuos/Bamboo/
  Cintiq, USB and Bluetooth), `hid-uclogic.ko` (Huion/UC-Logic),
  `hid-waltop.ko` (Waltop) drawing tablets and pen digitizers
* `azurelinux-desktop-usbserial-kmod` - `usbserial.ko` plus
  `ftdi_sio.ko`, `cp210x.ko`, `pl2303.ko`, `ch341.ko` - the chips
  behind most consumer USB-serial cables and adapters (Arduino, GPS
  mice, some docks and KVM switch config ports)
* `azurelinux-desktop-udl-kmod` - `udl.ko`, KMS/DRM support for
  USB-attached DisplayLink video adapters, common on docking stations
  and multi-monitor USB hubs without native DisplayPort/HDMI
  passthrough
* `azurelinux-desktop-usbeth-kmod` - `r8152.ko` (Realtek RTL8152/8153,
  nearly every USB-C dock/hub), `asix.ko` (older ASIX AX8817X),
  `ax88179_178a.ko` (newer ASIX USB3 gigabit) - a wired fallback when
  the built-in Wi-Fi chipset isn't covered
* `azurelinux-desktop-gamepad-kmod` - `xpad.ko` (wired Xbox
  controllers), `hid-sony.ko` (PS3/PS4 DualShock), `hid-playstation.ko`
  + `led-class-multicolor.ko` (PS5 DualSense, including its lightbar/
  mic-mute LED). The stock kernel already ships `CONFIG_HID_STEAM`
* `azurelinux-desktop-surface-kmod` - upstream Microsoft Surface SSAM
  (`surface_aggregator` + clients), `serdev`, `hid-microsoft`,
  `hid-multitouch` (no out-of-tree linux-surface fork)
* `azurelinux-desktop-sensors-kmod` - modules-load policy for stock
  hwmon/i2c sensors (no OOT rebuild)
* `azurelinux-desktop-performance-kmod` - modules-load + sysctl for
  stock zram/BBR/BFQ load, sched_autogroup, swappiness=10, split-lock
  and NMI watchdog knobs, zram-generator conf
  (see `findings/desktop-performance-policy.md`)
* `azurelinux-desktop-policy` - couples every sibling kmod RPM to the
  matching `kernel-core` so a kernel-only update cannot leave you
  without desktop hardware

Desktop performance on live/installer (not the canary): Fedora
`zram-generator`, `tuned` + `tuned-ppd` (desktop profile), `irqbalance`,
`thermald`, journald size caps, BFQ only on spinning disks. SELinux stays
enforcing.

Userspace/firmware stay on Azure packages where they exist:
`iwlwifi-*-firmware`, `intel-audio-firmware`, `alsa-ucm`, `bluez`, `NetworkManager-bluetooth`.

The signed kmod RPMs publish to a project DNF repo on GitHub Pages
([`https://sirredbeard.github.io/azurelinux-desktop/repo/`](https://sirredbeard.github.io/azurelinux-desktop/repo/)).
Live and installer images are supposed to ship
`/etc/yum.repos.d/azl-desktop-kmods.repo` (`gpgcheck=1`, project key under
`/etc/pki/rpm-gpg/RPM-GPG-KEY-azurelinux-desktop`) so a later kernel bump
can pull matching sibling kmods with `dnf`. If that file is missing on an
installed system, the kmods already on disk keep working, but there is no
repo path for updates until the file is restored.

Build and publish workflows:

* [`.github/workflows/publish-desktop-kmods.yml`](.github/workflows/publish-desktop-kmods.yml)
* [`scripts/build-desktop-kmods.sh`](scripts/build-desktop-kmods.sh)

Further reading:

* [`findings/out-of-tree-usb-kmods-pages.md`](findings/out-of-tree-usb-kmods-pages.md) - pipeline, upstream checks, anti-orphan policy
* [`findings/intel-laptop-host-vs-azl-drivers.md`](findings/intel-laptop-host-vs-azl-drivers.md) - host-vs-image hardware scorecard
* [`findings/plan-close-desktop-driver-gaps.md`](findings/plan-close-desktop-driver-gaps.md) - wave plan
* [`findings/azure-kernel-usbhid-kmod.md`](findings/azure-kernel-usbhid-kmod.md) - HID detail
* [`findings/usb-storage-missing-initrd.md`](findings/usb-storage-missing-initrd.md) - stick boot / storage
* [`findings/wifi-missing-on-bare-metal.md`](findings/wifi-missing-on-bare-metal.md) - Wi-Fi / `CONFIG_WLAN`
* [`findings/thinkpad-two-finger-scroll-rmi-smbus.md`](findings/thinkpad-two-finger-scroll-rmi-smbus.md) - ThinkPad pad scroll / RMI4
* [`findings/hypervisor-mouse-ps2-boxes.md`](findings/hypervisor-mouse-ps2-boxes.md) - Boxes PS/2 mouse / psmouse

Secure Boot note: These are project-built modules, not signed by the Azure kernel key.

## How do I use this

Every release is built straight from this repo's kickstart or kiwi files through the GitHub Actions workflows linked above, so it can always be reproduced from source. The nightly publication builds the live ISO, all live VM image formats, the installer ISO, and the canary container from the current default branch. It removes the preceding release, tags, and canary container versions first. There is intentionally only one current release, not an archive of old builds. Grab it from [Releases](https://github.com/sirredbeard/azurelinux-desktop/releases). Preview builds, the aarch64 live ISO today, publish as a pre-release next to it.

**PowerShell:**

```powershell
irm https://raw.githubusercontent.com/sirredbeard/azurelinux-desktop/main/scripts/Get-AzureLinuxDesktop.ps1 -OutFile Get-AzureLinuxDesktop.ps1
./Get-AzureLinuxDesktop.ps1 -Live
```

Swap `-Live` for whichever you want:

| Flag | Description |
| --- | --- |
| `-Live` | Live desktop ISO (default, boot/try it, no install) |
| `-Install` | Installer ISO (installs to a real or virtual disk) |
| `-Kvm` | Live desktop, pre-built qcow2 for QEMU/KVM |
| `-Hyperv` | Live desktop, pre-built VHDX for Hyper-V |
| `-VirtualBox` | Live desktop, pre-built VDI for VirtualBox |
| `-VMWare` | Live desktop, pre-built VMDK for VMware |

Don't have [PowerShell](https://github.com/PowerShell/PowerShell)? [Get it](https://learn.microsoft.com/en-us/powershell/scripting/install/install-powershell)!

Build artifacts run over GitHub's 2 GiB cap on releases, so it ships as split parts plus a `.sha256` manifest, and VHDX/VDI/VMDK also ship 7z-compressed on top (qemu-img only compresses qcow2 natively). The script handles all of that for you: downloading every part, reassembling, verifying, and decompressing, using [`aria2c`](https://aria2.github.io/) if it's on PATH for faster downloads, falling back to `Invoke-WebRequest` otherwise. `-OutputDirectory <path>` and `-KeepParts` combine with any of the flags above. 

See [`scripts/Get-AzureLinuxDesktop.ps1`](scripts/Get-AzureLinuxDesktop.ps1) for the full flag reference, more example invocations, and why assets are packaged this way.

On Linux or macOS, download the parts and the manifest by hand from the Releases page, then reassemble and verify with:

```bash
cat azurelinux-desktop-live.iso.split.*.part > azurelinux-desktop-live.iso
sha256sum -c azurelinux-desktop-live.iso.sha256
```

VHDX, VDI, and VMDK reassemble to a `.7z` instead of the disk image itself, so add one more step after the checksum passes:

```bash
cat azurelinux-desktop-live.vhdx.7z.split.*.part > azurelinux-desktop-live.vhdx.7z
sha256sum -c azurelinux-desktop-live.vhdx.7z.sha256
7z x azurelinux-desktop-live.vhdx.7z
```

[`scripts/qemu-test-live-iso.sh`](scripts/qemu-test-live-iso.sh) boots the reassembled live ISO with `-cpu host`, a QEMU USB tablet, and a real GTK window, so you can actually watch the desktop and test pointer input instead of squinting at serial output. The USB tablet is deliberate: it exercises the image's project-provided `usbhid` module rather than QEMU's default PS/2 mouse path.

### Using the installer ISO

The installer is **text-mode Anaconda**, same as Microsoft's own Azure Linux installer media. It is not a graphical desktop installer.

What you will see:

1. Boot the ISO. A small live environment comes up.
2. You set an **administrator username and password** first.
3. Anaconda then launches for the rest of the install.
4. **Storage starts incomplete on purpose.** Disk partitioning is left to Anaconda's interactive TUI. You pick the target disk, layout, and optional encryption yourself:

<img width="677" height="231" alt="Screenshot From 2026-08-04 11-14-50" src="https://github.com/user-attachments/assets/e0048e0b-ba81-4567-b27f-3916ef3ca972" />

5. Language, time zone, and similar spokes ship with defaults. Change them if you care. Storage is the spoke that blocks **begin installation** until you finish it.
6. The package payload installs from the offline repo on the ISO. No network is required for that step.

After install, reboot into the new system and sign in with the admin account you created.

[`scripts/qemu-test-install-iso.sh`](scripts/qemu-test-install-iso.sh) boots the installer ISO in QEMU with a persistent qcow2 target disk:

```bash
./scripts/qemu-test-install-iso.sh /path/to/azurelinux-desktop-install.iso
```

[`scripts/qemu-test-disk-image.sh`](scripts/qemu-test-disk-image.sh) boots a qcow2/VHDX disk image directly (headless, serial console, real UEFI/OVMF firmware, `-snapshot` by default so it never modifies the artifact):

```bash
./scripts/qemu-test-disk-image.sh /path/to/azurelinux-desktop-live.qcow2
```

The `-Kvm`/`-Hyperv`/`-VirtualBox`/`-VMWare` disk images all skip the install step entirely, boot the qcow2 straight in QEMU/KVM, attach the VHDX to a Hyper-V Generation 2 VM, attach the VDI to a VirtualBox VM, or attach the VMDK to a VMware Workstation/Player VM (UEFI), and you're at the desktop with no Anaconda run needed. All four start from the same grown qcow2. VHDX, VDI, and VMDK are produced with `qemu-img convert` only. This project boot-tests the qcow2 path. The other three formats are not boot-tested here yet (no Hyper-V, VirtualBox, or VMware in this environment on purpose), so treat them as best-effort container conversions until someone runs them on the real hypervisor.

Real hardware follows the same media path once you burn or flash the live or installer ISO. Dual-boot on bare metal is already being used for development; treat a full-disk install as destructive and unforgiving.

### Default accounts

The live ISO and pre-built disk images autologin as Fedora-style `liveuser` (no password, passwordless `sudo`). Nothing to type. They are throwaway test images.

On the installer ISO, there is no fixed account. You set the administrator username and password in the text installer before the payload runs.

## Where do I get help

This is a one-person experiment, not a supported project. Open an issue if something here is wrong, or if you have found a fix to one of the open conflicts. I would genuinely like to know. Do not expect support running this on your own hardware.

## License

Code original to this repository is MIT licensed. The built images pull in
Azure Linux, Fedora and GNOME, PowerShell, Visual Studio Code Insiders,
Microsoft Edge Canary, .NET, GitHub CLI, GitHub Desktop, GitHub Copilot CLI,
GitHub Copilot, the unofficial Microsoft Copilot Flatpak, and edit, each under its own license - see
[LICENSE](LICENSE) for the full text and per-component acknowledgements.

This is a personal proof-of-concept project. It is not affiliated with,
sponsored by, or endorsed by Microsoft, the Fedora Project, Red Hat, the
GNOME Foundation, or GitHub. Microsoft, Azure, Azure Linux, Windows,
Microsoft Edge, Visual Studio Code, PowerShell, GitHub, GitHub Desktop,
and GitHub Copilot are trademarks of the Microsoft group of companies.
Fedora is a trademark of Red Hat, Inc. GNOME is a trademark of the GNOME
Foundation. Linux is the registered trademark of Linus Torvalds in the
United States and other countries. No ownership of any of these names,
logos, or trademarks is claimed.
