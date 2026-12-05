#!/usr/bin/env bash
# check-live-session-disk-gate.sh
#
# Purpose: Fail if the live-session dconf drop-in can reach a disk
#   image again (issue #92). assets/dconf/db/local.d/10-azl-live-session
#   turns screen lock off for the live ISO, where never locking is the
#   right call. The disk images are built from the same kickstart with
#   livemedia-creator --make-disk, so the shared %post stages the file
#   there too unless the disk variant removes it. The gate is the
#   removal block in the disk-image variant %post that
#   .github/workflows/build-live-iso.yml appends when it renders
#   azurelinux-desktop-live-disk.ks. The KIWI installer never staged
#   the file; keep it that way.
# Usage:   ./scripts/check-live-session-disk-gate.sh
# Needs:   bash, grep, sed, awk, mktemp
# CI:      Yes. Packaging Checks workflow.

set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."
status=0

fail() {
    echo "error: $1" >&2
    status=1
}

asset="assets/dconf/db/local.d/10-azl-live-session"
ks="kickstart/azurelinux-desktop-live.ks"
workflow=".github/workflows/build-live-iso.yml"

# The drop-in itself still exists and still disables the lock. If the
# settings change, this check is guarding the wrong file.
grep -q '^lock-enabled=false' "$asset" \
    || fail "$asset no longer sets lock-enabled=false"

# The live ISO keeps the drop-in: the shared kickstart still stages it.
grep -q 'dconf/db/local.d/10-azl-live-session' "$ks" \
    || fail "$ks no longer stages 10-azl-live-session for the live ISO"

# The disk variant removes it and recompiles the dconf database. Both
# lines have to sit in the disk-image job's appended %post, after the
# "Build disk-image kickstart variant" step that renders the disk
# kickstart.
disk_section="$(mktemp)"
trap 'rm -f "$disk_section"' EXIT
sed -n '/Build disk-image kickstart variant/,$p' "$workflow" > "$disk_section"
rm_line="$(awk 'index($0, "rm -f /etc/dconf/db/local.d/10-azl-live-session") { print NR; exit }' "$disk_section")"
if [ -z "$rm_line" ]; then
    fail "$workflow disk variant does not remove 10-azl-live-session"
elif ! awk -v start="$rm_line" 'NR > start && NR <= start + 3 && /dconf update/ { ok = 1 } END { exit !ok }' "$disk_section"; then
    fail "$workflow disk variant does not run dconf update after removing 10-azl-live-session"
fi

# The KIWI installer path never staged the file. Keep it out.
if grep -rq '10-azl-live-session' kiwi/; then
    fail "kiwi/ stages 10-azl-live-session"
fi

if [ "$status" -eq 0 ]; then
    echo "live-session disk gate: ok"
fi
exit "$status"
