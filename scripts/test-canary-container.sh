#!/usr/bin/env bash
# test-canary-container.sh
#
# Purpose: Policy tests against a canary OCI image: DNF update and
#   upgrade-skip gate, Azure vs Fedora origins, project tools,
#   preinstalled Microsoft Copilot Flatpak
#   plus Pages remote reachability, sample Flatpak, Plymouth package policy.
# Usage:   ./scripts/test-canary-container.sh IMAGE_REF
# Needs:   podman/docker; network for some checks.
# CI:      Yes. release.yml canary job.

set -euo pipefail

LOG_DIR="${AZL_CANARY_TEST_LOG_DIR:-${AZL_HYBRID_TEST_LOG_DIR:-/logs}}"
mkdir -p "$LOG_DIR"
exec > >(tee "$LOG_DIR/test-canary-container.log") 2>&1

run_dnf() {
    local name="$1"
    shift
    dnf5 "$@" | tee "$LOG_DIR/$name.log"
}

assert_rpm_source() {
    local package="$1"
    local expected_release="$2"
    local release
    release="$(rpm -q --qf '%{RELEASE}\n' "$package")"
    printf '%s %s\n' "$package" "$release" | tee -a "$LOG_DIR/package-origins.log"
    [[ "$release" == *"$expected_release"* ]] || {
        echo "error: $package has release $release, expected $expected_release" >&2
        exit 1
    }
}

dnf5 repolist --enabled | tee "$LOG_DIR/enabled-repositories.log"
# Install policy only; Requires pull every sibling at the kernel EVR.
dnf5 install -y --refresh \
    kernel azurelinux-desktop-policy \
    | tee "$LOG_DIR/desktop-kmod-resolve.log"
grep -Fq "azurelinux-desktop-policy" "$LOG_DIR/desktop-kmod-resolve.log"
grep -Fq "azurelinux-desktop-usbhid-kmod" "$LOG_DIR/desktop-kmod-resolve.log"
grep -Fq "azurelinux-desktop-storage-kmod" "$LOG_DIR/desktop-kmod-resolve.log"
grep -Fq "azurelinux-desktop-intel-kmod" "$LOG_DIR/desktop-kmod-resolve.log"
grep -Fq "azurelinux-desktop-sound-kmod" "$LOG_DIR/desktop-kmod-resolve.log"
grep -Fq "azurelinux-desktop-bluetooth-kmod" "$LOG_DIR/desktop-kmod-resolve.log"
grep -Fq "azurelinux-desktop-uvc-kmod" "$LOG_DIR/desktop-kmod-resolve.log"
grep -Fq "azurelinux-desktop-thinkpad-kmod" "$LOG_DIR/desktop-kmod-resolve.log"
grep -Fq "azurelinux-desktop-hid-multitouch-kmod" "$LOG_DIR/desktop-kmod-resolve.log"
grep -Fq "azurelinux-desktop-touchpad-kmod" "$LOG_DIR/desktop-kmod-resolve.log"
grep -Fq "azurelinux-desktop-logitech-kmod" "$LOG_DIR/desktop-kmod-resolve.log"
grep -Fq "azurelinux-desktop-hid-quirks-kmod" "$LOG_DIR/desktop-kmod-resolve.log"
grep -Fq "azurelinux-desktop-tablet-kmod" "$LOG_DIR/desktop-kmod-resolve.log"
grep -Fq "azurelinux-desktop-usbserial-kmod" "$LOG_DIR/desktop-kmod-resolve.log"
grep -Fq "azurelinux-desktop-udl-kmod" "$LOG_DIR/desktop-kmod-resolve.log"
grep -Fq "azurelinux-desktop-usbeth-kmod" "$LOG_DIR/desktop-kmod-resolve.log"
grep -Fq "azurelinux-desktop-gamepad-kmod" "$LOG_DIR/desktop-kmod-resolve.log"
grep -Fq "azurelinux-desktop-acpi-battery-kmod" "$LOG_DIR/desktop-kmod-resolve.log"
grep -Fq "azurelinux-desktop-dell-kmod" "$LOG_DIR/desktop-kmod-resolve.log"
grep -Fq "azurelinux-desktop-asus-kmod" "$LOG_DIR/desktop-kmod-resolve.log"
grep -Fq "azurelinux-desktop-huawei-kmod" "$LOG_DIR/desktop-kmod-resolve.log"
grep -Fq "azurelinux-desktop-system76-kmod" "$LOG_DIR/desktop-kmod-resolve.log"
grep -Fq "azurelinux-desktop-samsung-kmod" "$LOG_DIR/desktop-kmod-resolve.log"
grep -Fq "azurelinux-desktop-fujitsu-kmod" "$LOG_DIR/desktop-kmod-resolve.log"
grep -Fq "azurelinux-desktop-surface-kmod" "$LOG_DIR/desktop-kmod-resolve.log"
grep -Fq "azurelinux-desktop-sensors-kmod" "$LOG_DIR/desktop-kmod-resolve.log"
grep -Fq "azurelinux-desktop-performance-kmod" "$LOG_DIR/desktop-kmod-resolve.log"
kver="$(rpm -q --qf '%{VERSION}-%{RELEASE}.%{ARCH}' kernel-core)"
# usbhid, usb-storage, and uas are stock now (issue #14): the AZL
# kernel ships them under kernel/, and the usbhid/storage kmod
# packages are conf-only load policy. Fail if an out-of-tree copy
# comes back, or if the stock copy goes missing.
for name in usbhid usb-storage uas; do
    test ! -e "/usr/lib/modules/$kver/extra/azurelinux-desktop/$name.ko"
done
ls /usr/lib/modules/$kver/kernel/drivers/hid/usbhid/usbhid.ko* >/dev/null
ls /usr/lib/modules/$kver/kernel/drivers/usb/storage/usb-storage.ko* >/dev/null
ls /usr/lib/modules/$kver/kernel/drivers/usb/storage/uas.ko* >/dev/null
test -f "/usr/lib/modules/$kver/extra/azurelinux-desktop/iwlwifi.ko"
test -f "/usr/lib/modules/$kver/extra/azurelinux-desktop/iwlmvm.ko"
test -f "/usr/lib/modules/$kver/extra/azurelinux-desktop/iwldvm.ko"
test -f "/usr/lib/modules/$kver/extra/azurelinux-desktop/iwlmld.ko"
test -f "/usr/lib/modules/$kver/extra/azurelinux-desktop/bluetooth.ko"
test -f "/usr/lib/modules/$kver/extra/azurelinux-desktop/btusb.ko"
test -f "/usr/lib/modules/$kver/extra/azurelinux-desktop/uvcvideo.ko"
test -f "/usr/lib/modules/$kver/extra/azurelinux-desktop/thinkpad_acpi.ko"
# typec is stock and its package is gone (issue #14).
test ! -e "/usr/lib/modules/$kver/extra/azurelinux-desktop/typec.ko"
test ! -e "/usr/lib/modules/$kver/extra/azurelinux-desktop/typec_ucsi.ko"
test ! -e "/usr/lib/modules/$kver/extra/azurelinux-desktop/ucsi_acpi.ko"
ls /usr/lib/modules/$kver/kernel/drivers/usb/typec/typec.ko* >/dev/null
ls /usr/lib/modules/$kver/kernel/drivers/usb/typec/ucsi/typec_ucsi.ko* >/dev/null
ls /usr/lib/modules/$kver/kernel/drivers/usb/typec/ucsi/ucsi_acpi.ko* >/dev/null
test -f "/usr/lib/modules/$kver/extra/azurelinux-desktop/serdev.ko"
test -f "/usr/lib/modules/$kver/extra/azurelinux-desktop/surface_aggregator.ko"
test -f "/usr/lib/modules/$kver/extra/azurelinux-desktop/hid-microsoft.ko"
test -f "/usr/lib/modules/$kver/extra/azurelinux-desktop/hid-multitouch.ko"
test -f "/usr/lib/modules/$kver/extra/azurelinux-desktop/elan_i2c.ko"
# rmi_core/rmi_i2c only ship when drivers/input/rmi4 was present at build
# time; elan_i2c alone is a valid touchpad-kmod set otherwise.
if [[ -f "/usr/lib/modules/$kver/extra/azurelinux-desktop/rmi_core.ko" ]]; then
    test -f "/usr/lib/modules/$kver/extra/azurelinux-desktop/rmi_i2c.ko"
fi
test -f "/usr/lib/modules/$kver/extra/azurelinux-desktop/hid-logitech-dj.ko"
test -f "/usr/lib/modules/$kver/extra/azurelinux-desktop/hid-logitech-hidpp.ko"
test -f "/usr/lib/modules/$kver/extra/azurelinux-desktop/hid-asus.ko"
test -f "/usr/lib/modules/$kver/extra/azurelinux-desktop/hid-elan.ko"
test -f "/usr/lib/modules/$kver/extra/azurelinux-desktop/wacom.ko"
test -f "/usr/lib/modules/$kver/extra/azurelinux-desktop/hid-uclogic.ko"
test -f "/usr/lib/modules/$kver/extra/azurelinux-desktop/hid-waltop.ko"
test -f "/usr/lib/modules/$kver/extra/azurelinux-desktop/usbserial.ko"
test -f "/usr/lib/modules/$kver/extra/azurelinux-desktop/ftdi_sio.ko"
test -f "/usr/lib/modules/$kver/extra/azurelinux-desktop/cp210x.ko"
test -f "/usr/lib/modules/$kver/extra/azurelinux-desktop/pl2303.ko"
test -f "/usr/lib/modules/$kver/extra/azurelinux-desktop/ch341.ko"
test -f "/usr/lib/modules/$kver/extra/azurelinux-desktop/udl.ko"
test -f "/usr/lib/modules/$kver/extra/azurelinux-desktop/r8152.ko"
test -f "/usr/lib/modules/$kver/extra/azurelinux-desktop/asix.ko"
test -f "/usr/lib/modules/$kver/extra/azurelinux-desktop/ax88179_178a.ko"
test -f "/usr/lib/modules/$kver/extra/azurelinux-desktop/xpad.ko"
test -f "/usr/lib/modules/$kver/extra/azurelinux-desktop/hid-sony.ko"
test -f "/usr/lib/modules/$kver/extra/azurelinux-desktop/led-class-multicolor.ko"
test -f "/usr/lib/modules/$kver/extra/azurelinux-desktop/hid-playstation.ko"
test -f "/usr/lib/modules/$kver/extra/azurelinux-desktop/battery.ko"
test -f "/usr/lib/modules/$kver/extra/azurelinux-desktop/ideapad-laptop.ko"
test -f "/usr/lib/modules/$kver/extra/azurelinux-desktop/ymc.ko"
test -f "/usr/lib/modules/$kver/extra/azurelinux-desktop/dell-laptop.ko"
test -f "/usr/lib/modules/$kver/extra/azurelinux-desktop/asus-wmi.ko"
test -f "/usr/lib/modules/$kver/extra/azurelinux-desktop/asus-nb-wmi.ko"
test -f "/usr/lib/modules/$kver/extra/azurelinux-desktop/huawei-wmi.ko"
test -f "/usr/lib/modules/$kver/extra/azurelinux-desktop/system76_acpi.ko"
test -f "/usr/lib/modules/$kver/extra/azurelinux-desktop/samsung-laptop.ko"
test -f "/usr/lib/modules/$kver/extra/azurelinux-desktop/fujitsu-laptop.ko"
# ALSA controller module name uses hyphens from upstream
test -f "/usr/lib/modules/$kver/extra/azurelinux-desktop/snd-hda-intel.ko" \
    || test -f "/usr/lib/modules/$kver/extra/azurelinux-desktop/snd_hda_intel.ko"
for name in iwlwifi iwlmvm iwldvm iwlmld \
    bluetooth btusb uvcvideo thinkpad_acpi \
    serdev surface_aggregator r8152 asix ax88179_178a xpad battery \
    ideapad-laptop ymc dell-laptop asus-wmi asus-nb-wmi huawei-wmi \
    system76_acpi samsung-laptop fujitsu-laptop wacom \
    usbserial ftdi_sio cp210x pl2303 ch341 udl; do
    modinfo -F vermagic "/usr/lib/modules/$kver/extra/azurelinux-desktop/$name.ko" \
        | grep -Fq "$kver"
done
# Hyphenated Surface HID module names
for name in hid-microsoft hid-multitouch hid-logitech-dj hid-logitech-hidpp \
    hid-asus hid-elan hid-sony hid-playstation hid-uclogic hid-waltop; do
    modinfo -F vermagic "/usr/lib/modules/$kver/extra/azurelinux-desktop/$name.ko" \
        | grep -Fq "$kver"
done
# I2C-native touchpad modules (elan_i2c ships alone if rmi4 files unavailable)
for name in rmi_core rmi_i2c elan_i2c led-class-multicolor; do
    mod="/usr/lib/modules/$kver/extra/azurelinux-desktop/$name.ko"
    [[ -f "$mod" ]] || continue
    modinfo -F vermagic "$mod" | grep -Fq "$kver"
done
# storage-kmod (conf-only, stock modules) ships both new + legacy
# dracut drop-in names; usbhid-kmod (conf-only) ships its dracut and
# modules-load drop-ins. Early USB input and USB root depend on these.
test -f /etc/dracut.conf.d/90-azurelinux-desktop-storage.conf
test -f /etc/dracut.conf.d/90-azurelinux-desktop-usb-storage.conf
test -f /etc/dracut.conf.d/90-azurelinux-desktop-usbhid.conf
test -f /etc/modules-load.d/azurelinux-desktop-usbhid.conf
test -f /etc/modules-load.d/azurelinux-desktop-sound.conf
test -f /etc/modules-load.d/azurelinux-desktop-bluetooth.conf
test -f /etc/modules-load.d/azurelinux-desktop-sensors.conf
test -f /etc/modules-load.d/azurelinux-desktop-performance.conf
test -f /etc/sysctl.d/99-azurelinux-desktop-performance.conf
grep -Eq '^[[:space:]]*vm\.swappiness[[:space:]]*=[[:space:]]*10[[:space:]]*$' \
    /etc/sysctl.d/99-azurelinux-desktop-performance.conf
grep -Eq '^[[:space:]]*net\.ipv4\.tcp_congestion_control[[:space:]]*=[[:space:]]*bbr[[:space:]]*$' \
    /etc/sysctl.d/99-azurelinux-desktop-performance.conf
grep -Eq '^[[:space:]]*kernel\.sched_autogroup_enabled[[:space:]]*=[[:space:]]*1[[:space:]]*$' \
    /etc/sysctl.d/99-azurelinux-desktop-performance.conf
grep -Eq '^[[:space:]]*zram[[:space:]]*$' /etc/modules-load.d/azurelinux-desktop-performance.conf
grep -Eq '^[[:space:]]*tcp_bbr[[:space:]]*$' /etc/modules-load.d/azurelinux-desktop-performance.conf
grep -Eq '^[[:space:]]*sch_fq[[:space:]]*$' /etc/modules-load.d/azurelinux-desktop-performance.conf
test -f /etc/systemd/zram-generator.conf \
    || test -f /usr/lib/systemd/zram-generator.conf
# Project journal/iosched assets (staged at canary build; not from the kmod RPM).
test -f /etc/systemd/journald.conf.d/50-azurelinux-desktop.conf
grep -Fq 'SystemMaxUse=200M' /etc/systemd/journald.conf.d/50-azurelinux-desktop.conf
test -f /etc/udev/rules.d/60-azurelinux-desktop-iosched.rules
grep -Fq 'rotational' /etc/udev/rules.d/60-azurelinux-desktop-iosched.rules
grep -Fq 'ATTR{power/persist}="1"' /etc/udev/rules.d/99-azurelinux-desktop-usb-persist.rules
# Do not force-load HDA or btusb at boot (VM -ENODEV / ThinkPad HCI race).
! grep -qE '^[[:space:]]*snd-hda-intel[[:space:]]*$' /etc/modules-load.d/azurelinux-desktop-sound.conf
! grep -qE '^[[:space:]]*btusb[[:space:]]*$' /etc/modules-load.d/azurelinux-desktop-bluetooth.conf
test -f /etc/modprobe.d/azurelinux-desktop-bluetooth.conf
grep -q 'softdep btusb pre: thinkpad_acpi' /etc/modprobe.d/azurelinux-desktop-bluetooth.conf
# AZL has no snd-seq; override Fedora dist-alsa install hook.
test -f /etc/modprobe.d/azurelinux-desktop-alsa.conf
grep -q 'ignore-install snd-pcm' /etc/modprobe.d/azurelinux-desktop-alsa.conf
run_dnf dnf-update update --refresh -y
run_dnf dnf-upgrade upgrade -y
# Upgrade-skip gate (#65). dnf exits 0 when it skips a package, and
# the upgrade pass above runs against a rootfs built from the same
# repos, so neither the exit code nor the pass itself notices the
# failure that hits installed systems: a package that ships in both
# AZL base and Fedora under the same name, is not in
# FEDORA_EXCLUDES, and whose Fedora build can never install (an
# exact version lock on a clawed-back package, or a soname bump
# that strands an AZL dependent). Two checks, both keyed on the
# failure signature, not on package names:
#   1. The upgrade pass must not report skipped packages.
#   2. A --best upgrade must resolve. --best turns a quiet skip
#      into a hard solver failure at any repo snapshot, so the
#      gate does not depend on the image being stale.
if grep -Eq '^Skipping packages with (conflicts|broken dependencies)' \
    "$LOG_DIR/dnf-upgrade.log"; then
    echo "error: dnf upgrade skipped packages:" >&2
    grep -A10 '^Skipping packages' "$LOG_DIR/dnf-upgrade.log" >&2
    exit 1
fi
run_dnf dnf-upgrade-best upgrade -y --best
# ovfenv is not a sample anymore: it cannot install on the Fedora
# 45 stack. It requires python3-libxml2. The AZL build of that pins
# AZL libxml2 2.12, which cannot sit next to the Fedora libxml2
# 2.15 ffmpeg-libs needs (libxml2.so.16), and the Fedora build
# needs python(abi) 3.15, which the claw-back excludes on purpose:
# the image ships AZL python3 3.14. telegraf is the AZL sample.
run_dnf dnf-install-samples install -y \
    telegraf \
    dconf-editor gnome-sudoku idle3

: > "$LOG_DIR/package-origins.log"
assert_rpm_source telegraf '.azl4'
assert_rpm_source dconf-editor '.fc45'
assert_rpm_source gnome-sudoku '.fc45'
# python3-idle follows the image python, which is AZL 3.14 by
# design, so idle is the AZL build, not Fedora's python 3.15 one.
assert_rpm_source python3-idle '.azl4'
assert_rpm_source gnome-backgrounds '.fc45'
assert_rpm_source gnome-terminal '.fc45'
test -s /etc/dconf/db/local
DCONF_PROFILE=user dconf read /org/gnome/desktop/background/picture-uri-dark \
    | grep -Fq "file:///usr/share/backgrounds/azurelinux/adwaita-d.jpg"
DCONF_PROFILE=user dconf read /org/gnome/shell/keybindings/show-screenshot-ui \
    | grep -Fq "<Shift><Super>s"
grep -Fq "show-screenshot-ui=['Print', '<Shift><Super>s']" \
    /etc/dconf/db/local.d/00-azl-desktop-defaults
test -x /usr/local/bin/azl-powershell-terminal
test -f /usr/share/applications/org.azurelinux.PowerShell.desktop
grep -Fxq 'StartupWMClass=org.azurelinux.PowerShell' /usr/share/applications/org.azurelinux.PowerShell.desktop

{
    echo '=== RPM versions ==='
    rpm -q \
        azurelinux-release dnf5 flatpak glib2 gtk4 dconf \
        gnome-backgrounds gnome-terminal \
        microsoft-edge-canary code-insiders gh github-desktop \
        powershell azure-cli plymouth git github \
        google-noto-color-emoji-fonts default-fonts-core-emoji \
        libva intel-media-driver intel-mediasdk ffmpeg \
        gstreamer1-plugin-libav gstreamer1-plugin-openh264 \
        gstreamer1-plugins-ugly gstreamer1-plugins-bad-freeworld \
        gstreamer1-plugins-bad-free mesa-dri-drivers mesa-vulkan-drivers \
        vulkan-loader libvdpau
    echo
    echo '=== Intel media / H.264 stack (must be nonfree iHD, not free-only) ==='
    if rpm -q libva-intel-media-driver >/dev/null 2>&1; then
        echo "error: libva-intel-media-driver (Fedora free) must not be installed" >&2
        exit 1
    fi
    rpm -q --qf '%{NAME}-%{VERSION}-%{RELEASE}.%{ARCH} %{VENDOR}\n' intel-media-driver
    # RPM Fusion nonfree puts iHD in dri-nonfree/. Product post links it into
    # dri/ so Azure Linux libva (no dri-nonfree search path) can load it.
    test -e /usr/lib64/dri-nonfree/iHD_drv_video.so
    test -e /usr/lib64/dri/iHD_drv_video.so
    test -f /etc/environment.d/50-azurelinux-desktop-libva.conf
    grep -Fq 'dri-nonfree' /etc/environment.d/50-azurelinux-desktop-libva.conf
    test -d /usr/lib64/gstreamer-1.0
    # rpmdb should be world-readable for non-root queries
    if [[ -f /usr/lib/sysimage/rpm/rpmdb.sqlite ]]; then
        stat -c '%a' /usr/lib/sysimage/rpm/rpmdb.sqlite | grep -E '^[4567][4567][4567]$' >/dev/null \
            || { echo "error: rpmdb.sqlite not world-readable" >&2; exit 1; }
    fi
    echo
    echo '=== RPM GPG keys for gpgcheck=1 repos ==='
    for key in \
        RPM-GPG-KEY-fedora-45-primary \
        RPM-GPG-KEY-microsoft \
        RPM-GPG-KEY-githubcli \
        RPM-GPG-KEY-shiftkey-desktop \
        RPM-GPG-KEY-rpmfusion-free-fedora-2020 \
        RPM-GPG-KEY-rpmfusion-nonfree-fedora-2020 \
        RPM-GPG-KEY-azurelinux-desktop
    do
        test -e "/etc/pki/rpm-gpg/$key" || {
            echo "error: missing $key" >&2
            exit 1
        }
    done
    # An expired key in a shipped file is imported into the rpmdb and
    # dnf5 then removes it on the first transaction, with a warning
    # that reads like a broken repo. Import each file into a scratch
    # rpmdb: rpm prints an expired-certificate warning for an expired
    # key and nothing for a valid one.
    key_db="$(mktemp -d)"
    for key in \
        RPM-GPG-KEY-fedora-45-primary \
        RPM-GPG-KEY-microsoft \
        RPM-GPG-KEY-githubcli \
        RPM-GPG-KEY-shiftkey-desktop \
        RPM-GPG-KEY-rpmfusion-free-fedora-2020 \
        RPM-GPG-KEY-rpmfusion-nonfree-fedora-2020 \
        RPM-GPG-KEY-azurelinux-desktop
    do
        import_out="$(rpm --dbpath "$key_db" --import "/etc/pki/rpm-gpg/$key" 2>&1)" || {
            echo "error: could not import $key" >&2
            exit 1
        }
        if printf '%s' "$import_out" | grep -qi 'expired'; then
            echo "error: $key contains an expired key" >&2
            exit 1
        fi
    done
    rm -rf "$key_db"
    echo
    echo '=== GitHub Copilot GUI system-git override ==='
    test -f /etc/environment.d/50-azurelinux-desktop-github-copilot.conf
    grep -Fxq 'LOCAL_GIT_DIRECTORY=/usr' \
        /etc/environment.d/50-azurelinux-desktop-github-copilot.conf
    test -x /usr/local/bin/azl-github-copilot
    grep -Fq 'LOCAL_GIT_DIRECTORY=/usr' /usr/local/bin/azl-github-copilot
    if [[ -f '/usr/share/applications/GitHub Copilot.desktop' ]]; then
        grep -Fq 'Exec=/usr/local/bin/azl-github-copilot' \
            '/usr/share/applications/GitHub Copilot.desktop'
    fi
    echo
    echo '=== .NET 11 (side-loaded tarball, not yum) ==='
    if [[ -x /usr/share/dotnet/dotnet ]]; then
        /usr/share/dotnet/dotnet --version
    elif command -v dotnet >/dev/null 2>&1; then
        dotnet --version
    else
        echo "error: dotnet 11 host missing" >&2
        exit 1
    fi
    (dotnet --version 2>/dev/null || /usr/share/dotnet/dotnet --version) | grep -E '^11\.' || {
        echo "error: expected .NET 11.x SDK" >&2
        exit 1
    }
    echo
    echo '=== Side-loaded command versions ==='
    timeout 20 copilot --version </dev/null || echo 'copilot --version timed out or failed'
    timeout 20 edit --version </dev/null || echo 'edit --version timed out or failed'
} | tee "$LOG_DIR/software-versions.log"

# Microsoft Copilot GTK Flatpak must already be on the image from the
# canary build (system install + Pages remote). Fail hard if missing.
{
    echo '=== Copilot desktop Flatpak (preinstalled) ==='
    flatpak info --system com.github.sirredbeard.copilot-desktop-gtk
    flatpak list --system --app --columns=application,version,origin \
        | grep -F 'com.github.sirredbeard.copilot-desktop-gtk'
    flatpak remotes --system --columns=name | grep -qx 'copilot-desktop-gtk'
    flatpak remotes --system --columns=name | grep -qx 'flathub'
    # Flathub AppStream baked at image build (GNOME Software catalog; issue #6).
    echo '=== Flathub AppStream (preseeded) ==='
    test -e /var/lib/flatpak/appstream/flathub/x86_64/active/appstream.xml \
        || test -e /var/lib/flatpak/appstream/flathub/x86_64/active/appstream.xml.gz
    test -d /var/lib/flatpak/appstream/flathub/x86_64/active/icons
    du -sh /var/lib/flatpak/appstream/flathub 2>/dev/null || true
    # Pages stream is GPG-signed; system remote must verify signatures.
    # Pure bash: the canary image is minimal and does not ship gawk/awk.
    if [[ -f /var/lib/flatpak/repo/config ]]; then
        insec=0
        found=0
        while IFS= read -r line || [[ -n "$line" ]]; do
            if [[ "$line" == '[remote "copilot-desktop-gtk"]' ]]; then
                insec=1
                continue
            fi
            if [[ "$line" == \[* ]]; then
                insec=0
                continue
            fi
            if (( insec )) && [[ "$line" == gpg-verify=true || "$line" == gpg-verify=1 ]]; then
                found=1
                break
            fi
        done < /var/lib/flatpak/repo/config
        if (( ! found )); then
            echo 'error: copilot-desktop-gtk missing gpg-verify=true in /var/lib/flatpak/repo/config' >&2
            exit 1
        fi
        echo 'OK: copilot-desktop-gtk gpg-verify=true'
    else
        echo 'error: missing /var/lib/flatpak/repo/config' >&2
        exit 1
    fi
} | tee "$LOG_DIR/copilot-flatpak-info.log"

# Pages OSTree must be reachable for updates (not just present on disk).
{
    echo '=== Copilot Flatpak remote reachability ==='
    curl -fsSL --retry 3 --retry-all-errors -o /dev/null \
        https://sirredbeard.github.io/copilot-desktop-gtk/repo/config
    curl -fsSL --retry 3 --retry-all-errors -o /dev/null \
        https://sirredbeard.github.io/copilot-desktop-gtk/com.github.sirredbeard.copilot-desktop-gtk.flatpakref
    # remote-ls talks to the registered remote over the network.
    flatpak remote-ls --system copilot-desktop-gtk \
        | grep -F 'com.github.sirredbeard.copilot-desktop-gtk'
} | tee "$LOG_DIR/copilot-flatpak-remote.log"

# The GLib unix-signal compat shim (issue #91) has to restore the
# names firewalld needs, in this rootfs, with these package versions.
# Probe with -sP, the flags in firewalld's shebang.
{
    echo '=== GLib unix-signal compat shim (issue #91) ==='
    python3 -sP /usr/local/bin/test-glib-unix-signals.py
    # Track Azure Linux: the shim is only needed while its PyGObject is
    # older than the release that carries the upstream GLib wrappers.
    pygobject="$(rpm -q --qf '%{VERSION}' python3-gobject-base)"
    echo "python3-gobject-base $pygobject"
    if [ "$(printf '%s\n3.55.3\n' "$pygobject" | sort -V | sed -n 1p)" = 3.55.3 ]; then
        echo 'NOTE: PyGObject now has the GLib unix wrappers, remove the shim (findings/firewalld-glib-unix-signal.md)'
    fi
} | tee "$LOG_DIR/glib-unix-compat.log"

flatpak remote-add --system --if-not-exists flathub \
    https://dl.flathub.org/repo/flathub.flatpakrepo
if flatpak install --system --noninteractive -y flathub \
    org.mozilla.firefox com.github.tchx84.Flatseal org.gnome.Polari \
    | tee "$LOG_DIR/flatpak-install.log"; then
    flatpak list --system --app --columns=application,version,origin \
        | tee "$LOG_DIR/flatpak-versions.log"
else
    echo "WARN: sample Flatpak install failed in canary container test environment; Copilot preinstall checks above remain authoritative." \
        | tee "$LOG_DIR/flatpak-install-warning.log"
fi
