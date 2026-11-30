#!/usr/bin/env bash
# check-esp-shim-grub.sh
#
# Purpose: Fail if any directory on an EFI system partition holds a
#   shim, or a shim fallback CSV, without the grub that shim loads.
#   A signed shim loads it's second stage as a bare file name
#   (Fedora builds shim with DEFAULT_LOADER=\grubx64.efi, no
#   directory), so the grub has to sit in the same directory as the
#   shim itself. Firmware with no usable NVRAM entries boots
#   \EFI\BOOT\BOOTX64.EFI, and shim's fallback (fbx64.efi) reads the
#   BOOTX64.CSV in a vendor directory and boots the shim named there,
#   so the BOOT directory and every vendor directory each need their
#   own grub. The live disk ESP in release 2026.11.16 held a shim and
#   BOOTX64.CSV in EFI/azurelinux and a shim and fbx64.efi in
#   EFI/BOOT, with no grub in either, and the VHDX did not boot on
#   Hyper-V (issue #47).
# Usage:   ./scripts/check-esp-shim-grub.sh <esp-root>
#   <esp-root> is a mounted ESP: the directory that contains EFI/.
# Needs:   bash, findutils. No root once the ESP is mounted.
# CI:      Called by scripts/validate-live-qcow2.sh on the disk ESP.

set -uo pipefail

ESP="${1:?Usage: $0 <esp-root>}"
EFI_DIR="$ESP/EFI"
FAILURES=0
SHIM_SEEN=0

if [ ! -d "$EFI_DIR" ]; then
    echo "  FAIL  no EFI directory under $ESP"
    exit 1
fi

has_file() {
    # $1 = dir, $2 = case-insensitive name pattern
    find "$1" -maxdepth 1 -iname "$2" -print -quit | grep -q .
}

require_grub() {
    # $1 = dir, $2 = grub file name, $3 = what the directory holds
    if has_file "$1" "$2"; then
        echo "  PASS  $1: $3, $2 present"
    else
        echo "  FAIL  $1: $3 but no $2"
        FAILURES=$(( FAILURES + 1 ))
    fi
}

for DIR in "$EFI_DIR"/*/; do
    [ -d "$DIR" ] || continue
    X64=0
    AA64=0
    CSV=0
    if has_file "$DIR" 'shimx64.efi' || has_file "$DIR" 'BOOTX64.EFI'; then
        X64=1
    fi
    if has_file "$DIR" 'shimaa64.efi' || has_file "$DIR" 'BOOTAA64.EFI'; then
        AA64=1
    fi
    if has_file "$DIR" 'BOOT*.CSV'; then
        CSV=1
    fi
    GENERIC=0
    if has_file "$DIR" 'shim.efi'; then
        GENERIC=1
    fi
    if [ "$X64" -eq 1 ]; then
        SHIM_SEEN=1
        require_grub "$DIR" 'grubx64.efi' 'holds an x86_64 shim'
    fi
    if [ "$AA64" -eq 1 ]; then
        SHIM_SEEN=1
        require_grub "$DIR" 'grubaa64.efi' 'holds an aarch64 shim'
    fi
    if [ "$GENERIC" -eq 1 ] && [ "$X64" -eq 0 ] && [ "$AA64" -eq 0 ]; then
        # shim.efi is the arch-neutral alias kiwi/post-bootloader.sh
        # fills: a copy of shimx64.efi or shimaa64.efi. The file name
        # does not say which arch, so require a grub for either one.
        SHIM_SEEN=1
        if has_file "$DIR" 'grubx64.efi' || has_file "$DIR" 'grubaa64.efi'; then
            echo "  PASS  $DIR: holds a shim.efi, a grub present"
        else
            echo "  FAIL  $DIR: holds a shim.efi but no grubx64.efi or grubaa64.efi"
            FAILURES=$(( FAILURES + 1 ))
        fi
    fi
    if [ "$CSV" -eq 1 ] && [ "$X64" -eq 0 ] && [ "$AA64" -eq 0 ] && [ "$GENERIC" -eq 0 ]; then
        # fallback reads the CSV and boots the shim it names in this
        # same directory. A CSV with no shim beside it names a file
        # that is not there, and the shim it would name needs it's
        # grub here too. Both halves are broken states.
        echo "  FAIL  $DIR: holds a BOOT*.CSV but no shim for fallback to boot"
        FAILURES=$(( FAILURES + 1 ))
        if has_file "$DIR" 'grub*.efi'; then
            echo "  PASS  $DIR: holds a BOOT*.CSV, a grub*.efi present"
        else
            echo "  FAIL  $DIR: holds a BOOT*.CSV but no grub*.efi"
            FAILURES=$(( FAILURES + 1 ))
        fi
    fi
done

if [ "$SHIM_SEEN" -eq 0 ]; then
    echo "  FAIL  no shim found in any directory on the ESP"
    FAILURES=$(( FAILURES + 1 ))
fi

[ "$FAILURES" -eq 0 ]
