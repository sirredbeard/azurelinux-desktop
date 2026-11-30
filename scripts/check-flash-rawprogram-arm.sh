#!/usr/bin/env bash
# check-flash-rawprogram-arm.sh
#
# Purpose: Fail if a Ventuno Q rawprogram file programs anything
#   other than the two OS partitions. The board's eMMC layout belongs
#   to the Qualcomm boot chain: p1 to p68 are the XBL, ABL and
#   firmware set in A/B slots, p69 is system-boot (GPT name "efi",
#   FAT32, 512 MiB), p70 is persist, and p71 is writable (GPT name
#   "system", ext4). A rawprogram that writes a GPT, a firmware
#   partition, or persist can brick the board in a way no ISO can
#   undo, so the flashable set's rawprogram is checked, not just
#   listed: exactly two <program> entries, label "efi" at sector
#   6031360 for 1048576 sectors and label "system" at sector
#   7141376 inside p71, both on physical partition 0, 512 byte
#   sectors, plain .img file names. Geometry read off the shipping
#   board's GPT on 2026-11-30 (sgdisk -p /dev/mmcblk0) and cross
#   checked against Arduino's stock rawprogram0.xml from build
#   20260729-248, which carries the same start sectors. See
#   findings/ventunoq-flash-package.md and issue #43.
# Usage:   ./scripts/check-flash-rawprogram-arm.sh <rawprogram.xml>
# Needs:   bash, python3
# CI:      Runs in build-flash-image-arm.yml after the flashable
#          set is assembled and before it is uploaded or published.

set -euo pipefail

xml="${1:?usage: check-flash-rawprogram-arm.sh <rawprogram.xml>}"
if [ ! -f "$xml" ]; then
    echo "check-flash-rawprogram: no such file: $xml" >&2
    exit 1
fi

python3 - "$xml" <<'PYEOF'
import sys
import re
import xml.etree.ElementTree as ET

path = sys.argv[1]

# Shipping board GPT (2026-11-30): p69 "efi" starts at 6031360 and
# runs 1048576 sectors; p71 "system" starts at 7141376 and ends at
# sector 124321758. Nothing outside those two ranges may be written.
EFI_START = 6031360
EFI_SECTORS = 1048576
SYS_START = 7141376
SYS_END = 124321758  # last sector of p71, inclusive

def fail(msg):
    print(f"check-flash-rawprogram: {msg}", file=sys.stderr)
    sys.exit(1)

try:
    root = ET.parse(path).getroot()
except ET.ParseError as e:
    fail(f"{path} does not parse as XML: {e}")

if root.tag != "data":
    fail(f"root element is <{root.tag}>, expected <data>")

for child in root:
    if child.tag != "program":
        fail(f"element <{child.tag}> is not a <program> entry; "
             "firehose operations like <erase> and <patch> are not "
             "part of the flashable set")

programs = root.findall("program")
if len(programs) != 2:
    fail(f"expected exactly 2 <program> entries, found {len(programs)}")

seen = {}
for p in programs:
    # No namespace-qualified attributes. ElementTree keeps x:foo
    # separate from foo, but qdl reads attributes by local name, so a
    # qualified duplicate earlier in the tag would be the value that
    # reaches the flash while this check reads the plain one.
    for attr in p.attrib:
        if "{" in attr or ":" in attr:
            fail(f"program entry has a namespace-qualified attribute: {attr}")
    label = p.get("label", "")
    if label not in ("efi", "system"):
        fail(f"program label {label!r} is not an OS partition; "
             "only 'efi' (p69) and 'system' (p71) may be programmed")
    if label in seen:
        fail(f"duplicate program entry for label {label!r}")
    seen[label] = p
    if p.get("physical_partition_number") != "0":
        fail(f"{label}: physical_partition_number is "
             f"{p.get('physical_partition_number')!r}, expected '0' (the eMMC)")
    if p.get("SECTOR_SIZE_IN_BYTES") != "512":
        fail(f"{label}: SECTOR_SIZE_IN_BYTES is "
             f"{p.get('SECTOR_SIZE_IN_BYTES')!r}, expected '512'")
    fn = p.get("filename", "")
    if not fn or "/" in fn or not fn.endswith(".img"):
        fail(f"{label}: filename {fn!r} is not a plain .img file name")
    if p.get("sparse") not in ("false", None):
        fail(f"{label}: sparse images are not part of the flashable set")

for label in ("efi", "system"):
    if label not in seen:
        fail(f"missing program entry for label {label!r}")

def sector(p, attr, label):
    # Canonical decimal only. Python's int() also accepts underscores,
    # signs, and surrounding whitespace, and qdl reads the attribute
    # with strtoul base 0 (a leading 0 means octal, and parsing stops
    # at the first non-digit), so a value this check reads as one
    # number can reach the flash as a different one. The stock
    # rawprogram files and ours both use plain decimal.
    v = p.get(attr)
    if v is None or not re.fullmatch(r"0|[1-9][0-9]*", v):
        fail(f"{label}: {attr} is {v!r}, expected a plain decimal sector number")
    return int(v)

efi = seen["efi"]
if sector(efi, "start_sector", "efi") != EFI_START:
    fail(f"efi: start_sector is {efi.get('start_sector')}, expected {EFI_START} (p69)")
if sector(efi, "num_partition_sectors", "efi") != EFI_SECTORS:
    fail(f"efi: num_partition_sectors is {efi.get('num_partition_sectors')}, "
         f"expected {EFI_SECTORS} (512 MiB)")

sysp = seen["system"]
start = sector(sysp, "start_sector", "system")
count = sector(sysp, "num_partition_sectors", "system")
if start != SYS_START:
    fail(f"system: start_sector is {start}, expected {SYS_START} (p71)")
if count <= 0 or start + count - 1 > SYS_END:
    fail(f"system: {count} sectors from {start} overruns p71 "
         f"(last sector {SYS_END})")

print("check-flash-rawprogram: OK: programs efi (p69) and system (p71) only")
PYEOF
