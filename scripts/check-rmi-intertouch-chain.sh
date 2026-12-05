#!/usr/bin/env bash
# check-rmi-intertouch-chain.sh
#
# Purpose: Fail if the Synaptics InterTouch chain loses one of the
#   links this project has to recreate in packaging, because the
#   Azure Linux kernel build leaves RMI4 unset and the reference
#   distros get these from the kernel build itself:
#     - the modprobe.d conf forces synaptics_intertouch=1 (the
#       compiled-in default only engages InterTouch for PNP IDs on
#       the kernel allowlist; unlisted pads stay in PS/2 mode)
#     - the conf carries no softdep load-order forcing (the kernel
#       tolerates late SMBus adapters and drivers by design:
#       notifier rescan for adapters, modalias autoload for drivers)
#     - the RMI module build compiles F11 and F12 into rmi_core (an
#       RMI device without them binds but produces no touch input)
#     - the dracut conf pulls psmouse, rmi_core and rmi_smbus into
#       the initramfs (the SMBus handoff happens once, at psmouse
#       probe time)
#     - the kmod specs run depmod, so the extra/ tree's
#       modules.alias maps i2c:rmi4_smbus to rmi_smbus and the
#       companion client psmouse creates autoloads by modalias
#   With a modules directory as $1 (a built or installed module
#   tree), also check the artifacts: the alias resolves in that
#   tree's modules.alias and the built rmi_core.ko carries F11/F12.
# Usage:   ./scripts/check-rmi-intertouch-chain.sh [modules-dir]
# Needs:   bash, grep; xz or zstd for compressed modules in $1 mode
# CI:      Runs in the Packaging Checks workflow on kmod build
#          script changes (source-level checks only). The artifact
#          checks run when the script is pointed at a built or
#          installed module tree by hand.

set -euo pipefail

if [[ $# -ge 1 ]]; then
    MODDIR_ARG=$(readlink -f "$1")
fi

cd "$(dirname "${BASH_SOURCE[0]}")/.."

fail() { echo "error: $*" >&2; exit 1; }

BUILD=scripts/build-desktop-kmods.sh
if [[ $# -eq 0 && ! -f "$BUILD" ]]; then
    fail "scripts/build-desktop-kmods.sh not found"
fi
if [[ -f "$BUILD" ]]; then
    grep -q '^options psmouse synaptics_intertouch=1$' "$BUILD" \
        || fail "modprobe.d conf no longer forces synaptics_intertouch=1"

    if grep -q '^softdep psmouse ' "$BUILD"; then
        fail "modprobe.d conf forces psmouse load order with a softdep again"
    fi

    # Scope the F11/F12 assertions to the psmouse chain's own RMI Makefile
    # heredoc: a second, independent touchpad RMI Makefile in the same
    # script carries the same defines and would mask a regression here.
    RMI_MAKE=$(awk '/cat > "\$RMI_DIR\/Makefile"/{f=1} f{print} f&&/^EOF$/{exit}' "$BUILD")
    [[ -n "$RMI_MAKE" ]] || fail "psmouse RMI Makefile heredoc not found in build script"
    if grep -q 'CONFIG_RMI4_I2C_MODULE' <<<"$RMI_MAKE"; then
        fail "psmouse RMI Makefile extraction leaked into the touchpad Makefile"
    fi
    grep -q '^ccflags-y += -DCONFIG_RMI4_F11=1' <<<"$RMI_MAKE" || fail "RMI build lost CONFIG_RMI4_F11"
    grep -q '^ccflags-y += -DCONFIG_RMI4_F12=1' <<<"$RMI_MAKE" || fail "RMI build lost CONFIG_RMI4_F12"
    grep -q '^rmi_core-y += rmi_f11.o' <<<"$RMI_MAKE" || fail "RMI build no longer links rmi_f11.o"
    grep -q '^rmi_core-y += rmi_f12.o' <<<"$RMI_MAKE" || fail "RMI build no longer links rmi_f12.o"

    grep -q '^add_drivers.*psmouse rmi_core rmi_smbus i2c-i801 i2c-piix4 i2c-smbus' "$BUILD" \
        || fail "dracut conf no longer pulls the full InterTouch chain into the initramfs"

    # Scope the depmod assertion to the psmouse package's own %post: other
    # kmod families run depmod in their scriptlets too and would mask the
    # psmouse %post losing the call that indexes the extra/ tree.
    grep -q '^%postun -n azurelinux-desktop-psmouse-kmod$' "$BUILD" \
        || fail "psmouse kmod %postun section not found in build script"
    PS_POST=$(awk '/^%post -n azurelinux-desktop-psmouse-kmod$/{f=1} /^%postun -n azurelinux-desktop-psmouse-kmod$/{f=0} f{print}' "$BUILD")
    [[ -n "$PS_POST" ]] || fail "psmouse kmod %post section not found in build script"
    grep -q '^/usr/sbin/depmod -a ' <<<"$PS_POST" \
        || fail "psmouse kmod %post no longer runs depmod"
fi

if [[ $# -ge 1 ]]; then
    MODDIR=$MODDIR_ARG
    [[ -f "$MODDIR/modules.alias" ]] || fail "no modules.alias under $MODDIR"
    grep -q '^alias i2c:rmi4_smbus rmi_smbus$' "$MODDIR/modules.alias" \
        || fail "modules.alias does not resolve i2c:rmi4_smbus to rmi_smbus"
    find "$MODDIR" -name 'rmi_smbus.ko*' -print -quit | grep -q . \
        || fail "no rmi_smbus.ko under $MODDIR"
    KO=$(find "$MODDIR" -name 'rmi_core.ko*' -print -quit)
    [[ -n "$KO" ]] || fail "no rmi_core.ko under $MODDIR"
    case "$KO" in
        *.xz) dump="xz -dc" ;;
        *.zst) dump="zstd -dc" ;;
        *) dump="cat" ;;
    esac
    grep -aq 'rmi_f11' < <($dump "$KO" 2>/dev/null) || fail "built rmi_core.ko has no F11"
    grep -aq 'rmi_f12' < <($dump "$KO" 2>/dev/null) || fail "built rmi_core.ko has no F12"
fi

echo "InterTouch chain checks passed."
