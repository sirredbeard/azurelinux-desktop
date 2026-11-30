#!/usr/bin/env bash
# check-iso-hybrid.sh
#
# Purpose: Fail if an ISO's hybrid system area is not there. The
#   installer ISO is a GPT image (kiwi, firmware="uefi"), and before
#   gpt_hybrid_mbr was set its MBR held a single protective 0xee
#   entry with no bootable partition, so fdisk shows no bootable
#   partition and Rufus on Windows treats the image as not
#   isohybrid and enforces DD mode (issue #18). This checks the
#   structure that has to survive every build: MBR signature, a
#   protective entry and a bootable entry in the MBR, a GPT with
#   an EFI system partition, and a UEFI El Torito entry.
# Usage:   ./scripts/check-iso-hybrid.sh <iso>
# Needs:   bash, dd, od, xorriso
# CI:      Runs in build-installer-iso.yml after the kiwi build and
#          in build-live-iso.yml after the hybrid MBR patch, in both
#          cases before the ISO is uploaded or published.
#
# Rufus also refuses ISO/File copy mode while the ISO carries a
# file over 4 GiB, because that mode writes the files onto a FAT32
# stick and our EFI grub cannot read NTFS or exFAT as a fallback.
# The largest file in the ISO is therefore a hard failure here,
# not a warning: the installer payload rides on the ISO itself
# (config-cdroot) instead of inside LiveOS/squashfs.img precisely
# so no single file crosses the FAT32 limit (issue #18).

set -euo pipefail

iso="${1:?usage: check-iso-hybrid.sh <iso>}"
if [ ! -f "$iso" ]; then
    echo "check-iso-hybrid: no such file: $iso" >&2
    exit 1
fi

fail=0
bad() { echo "check-iso-hybrid: $1" >&2; fail=1; }

# --- MBR -----------------------------------------------------------------
# Partition entries start at byte 446, 16 bytes each: byte 0 is the
# boot flag (0x80 = bootable), byte 4 the partition type.
mbr_hex="$(dd if="$iso" bs=512 count=1 status=none | od -An -tx1 -v | tr -d ' \n')"
if [ "${mbr_hex:1020:4}" != "55aa" ]; then
    bad "no MBR boot signature (0x55AA) in $iso"
fi

protective=0
bootable=0
for i in 0 1 2 3; do
    entry="${mbr_hex:$((892 + i * 32)):32}"
    [ -n "$entry" ] || continue
    if [ "${entry:8:2}" = "ee" ]; then
        protective=1
    fi
    if [ "${entry:0:2}" = "80" ]; then
        bootable=1
    fi
done
if [ "$protective" -ne 1 ]; then
    bad "MBR has no protective GPT entry (type 0xee)"
fi
if [ "$bootable" -ne 1 ]; then
    bad "MBR has no bootable partition entry (gpt_hybrid_mbr not applied?)"
fi

# --- GPT -----------------------------------------------------------------
gpt_sig="$(dd if="$iso" bs=1 skip=512 count=8 status=none)"
if [ "$gpt_sig" != "EFI PART" ]; then
    bad "no GPT header at LBA 1"
fi

# EFI system partition type GUID, in on-disk (little-endian) byte order.
esp_guid_hex="28732ac11ff8d211ba4b00a0c93ec93b"
gpt_entries_hex="$(dd if="$iso" bs=512 skip=2 count=32 status=none | od -An -tx1 -v | tr -d ' \n')"
case "$gpt_entries_hex" in
    *"$esp_guid_hex"*) ;;
    *) bad "GPT has no EFI system partition" ;;
esac

# --- El Torito -------------------------------------------------------------
report="$(xorriso -indev "$iso" -report_el_torito plain 2>/dev/null || true)"
if ! grep -q "UEFI" <<< "$report"; then
    bad "no UEFI El Torito boot image in $iso"
fi

# --- Rufus ISO mode: no file over the FAT32 limit -------------------------
largest="$(xorriso -indev "$iso" -find / -type f -exec lsdl -- 2>/dev/null \
    | awk '$5 ~ /^[0-9]+$/ && $5 > m { m = $5 } END { print m + 0 }' || true)"
if [ -n "${largest:-}" ] && [ "$largest" -gt 0 ]; then
    echo "check-iso-hybrid: largest file in ISO is $largest bytes"
    if [ "$largest" -gt 4294967295 ]; then
        bad "largest file is $largest bytes, over the 4294967295 byte FAT32 limit: Rufus will enforce DD mode (issue #18)"
    fi
fi

if [ "$fail" -ne 0 ]; then
    exit 1
fi
echo "check-iso-hybrid: hybrid MBR/GPT/El Torito structure OK in $iso"
