#!/usr/bin/env bash
# set-iso-hybrid-mbr.sh
#
# Purpose: Give a GPT ISO the bootable MBR entry xorriso writes for
#   mbr_force_bootable=on, in place, without rebuilding the ISO.
#   The lorax live ISO ships a protective-only MBR (one 0xee entry,
#   boot flag clear, slots 1-3 empty), so fdisk shows no bootable
#   partition and Rufus treats the image as not isohybrid and
#   enforces DD mode (issue #18). The KIWI installer ISO gets the
#   entry from KIWI itself (gpt_hybrid_mbr="true"); lorax has no
#   equivalent knob, and a xorriso -boot_image replay of a finished
#   ISO does not rewrite the system area on it's own.
#
#   What mbr_force_bootable=on writes next to the protective entry
#   (read back from a local xorriso A/B build, plain vs forced):
#   partition slot 2 = boot flag 0x80, type 0x00, start LBA 0,
#   1 sector. That is 16 bytes at offset 462 in sector 0. Nothing
#   else in the ISO changes: GPT, the appended ESP, El Torito and
#   every file are byte-identical.
#
# Usage:   ./scripts/set-iso-hybrid-mbr.sh <iso>
# Needs:   bash, python3
# CI:      Runs in build-live-iso.yml right after livemedia-creator,
#          before scripts/check-iso-hybrid.sh gates the result.
#
# Refuses to touch an ISO whose layout is not exactly the expected
# one: MBR signature present, slot 1 a protective 0xee entry, slot 2
# completely empty, and a GPT header at LBA 1.

set -euo pipefail

iso="${1:?usage: set-iso-hybrid-mbr.sh <iso>}"
if [ ! -f "$iso" ]; then
    echo "set-iso-hybrid-mbr: no such file: $iso" >&2
    exit 1
fi

python3 - "$iso" <<'PYEOF'
import sys

path = sys.argv[1]
with open(path, "r+b") as f:
    sector = bytearray(f.read(512))
    if len(sector) != 512 or sector[510:512] != b"\x55\xaa":
        sys.exit("set-iso-hybrid-mbr: no MBR boot signature (0x55AA)")
    slot1 = sector[446:462]
    slot2 = sector[462:478]
    if slot1[4] != 0xEE:
        sys.exit("set-iso-hybrid-mbr: MBR slot 1 is not a protective GPT entry (type 0xee)")
    if any(slot2):
        sys.exit("set-iso-hybrid-mbr: MBR slot 2 is not empty, refusing to overwrite it")
    f.seek(512)
    if f.read(8) != b"EFI PART":
        sys.exit("set-iso-hybrid-mbr: no GPT header at LBA 1")
    # The exact 16 bytes xorriso wrote for the forced build in the
    # A/B readback: 80 00 01 00 00 00 01 00 00000000 01000000
    # (boot flag 0x80, type 0x00, start LBA 0, 1 sector).
    entry = bytes.fromhex("80000100000001000000000001000000")
    assert len(entry) == 16
    sector[462:478] = entry
    f.seek(0)
    f.write(sector)
print("set-iso-hybrid-mbr: bootable MBR entry written to", path)
PYEOF
