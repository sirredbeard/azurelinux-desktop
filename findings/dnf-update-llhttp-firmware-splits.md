# dnf update skips llhttp, intel-npu-firmware, and iwlbluetooth-firmware

Same fight as libblkid-devel/libmount-devel, two shapes at once. `dnf update`
on a fresh install reported:

```
Skipping packages with conflicts:
 llhttp                  x86_64  9.4.4-1.fc45     fedora45-updates
 llhttp                  x86_64  9.3.1-4.azl4     azl-base
Skipping packages with broken dependencies:
 intel-npu-firmware      noarch  20261124-1.fc45  fedora45-updates
 iwlbluetooth-firmware   noarch  20261124-1.fc45  fedora45-updates
```

All three names are AZL-owned and none of them were in FEDORA_EXCLUDES, so
Fedora's newer builds leaked in as update candidates.

The firmware pair is the exact-NVR shape. Fedora's intel-npu-firmware
20261124-1.fc45 and iwlbluetooth-firmware 20261124-1.fc45 both hard-require
`linux-firmware-whence = 20261124-1.fc45`. Whence is clawed to AZL at
20261019-6.azl4, so the Fedora builds can never install. AZL ships both
names itself at 20261019-6.azl4, locked to AZL's whence the same way.
iwlbluetooth-firmware rides in as a Requires of AZL's iwlwifi-mvm/dvm/mld
firmware splits, which the installer lists explicitly.

llhttp is the soname shape. AZL ships llhttp 9.3.1-4.azl4
(libllhttp.so.9.3), and AZL's libgit2 1.9.7-2.azl4 requires
libllhttp.so.9.3()(64bit). Fedora's llhttp 9.4.4-1.fc45 ships
libllhttp.so.9.4 instead, so the solver cannot install it next to the
installed AZL pair and skips both llhttp candidates as conflicts.

Fix: add intel-npu-firmware and iwlbluetooth-firmware next to the other
firmware splits, and llhttp next to libzstd, in every FEDORA_EXCLUDES
list: kickstart/azurelinux-desktop-live.ks, kiwi/config.sh,
assets/yum.repos.d/azl-desktop-fedora.repo,
assets/yum.repos.d/azurelinux-desktop.repo. AZL ships all three, so
this just tells dnf to use the AZL builds.

Verified in a dnf --installroot simulation against the live repos
(AZL prod base, Fedora 45 release and updates, RPM Fusion), seeded
with the AZL builds an install actually lands. Before the fix the
simulation reproduced all three solver problems and the same
four-package skip summary as the report. After the fix the upgrade
run has no problem and no skip for any of the three names.

The rest of the dual-shipped firmware family is already clawed
(amd-gpu-firmware, intel-gpu-firmware, the iwlwifi splits, and the
rest). The other names both repos ship, dvb-firmware,
intel-vsc-firmware, mediatek-firmware and friends, are not installed
on the image, so they cannot dangle on update. If one ever joins the
installed set, it needs the same claw in the same pass.
