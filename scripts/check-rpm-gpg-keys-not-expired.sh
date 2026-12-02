#!/usr/bin/env bash
# check-rpm-gpg-keys-not-expired.sh
#
# Purpose: Fail if any key file vendored in assets/pki/rpm-gpg carries an
#   expired primary key. Every image surface (live kickstart, KIWI
#   installer, canary container) stages and imports these files, and
#   dnf5 removes an expired imported key on the first transaction, with
#   a warning that reads like a broken repo. An expired key also signs
#   nothing: rpm -Kv fails NOKEY for current packages once it is gone.
# Usage:   ./scripts/check-rpm-gpg-keys-not-expired.sh [KEYS_DIR]
#          KEYS_DIR defaults to assets/pki/rpm-gpg next to this repo.
# Needs:   gpg.
# CI:      Yes. Packaging Checks workflow.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
KEYS_DIR="${1:-$SCRIPT_DIR/../assets/pki/rpm-gpg}"
now="$(date +%s)"
status=0

shopt -s nullglob
for path in "$KEYS_DIR"/*; do
    base="$(basename "$path")"
    [[ "$base" == *.md ]] && continue
    # Symlinks resolve to a primary file that is checked on it's own pass.
    [[ -L "$path" ]] && continue
    [[ -f "$path" ]] || continue
    if ! listing="$(gpg --show-keys --with-colons "$path" 2>/dev/null)"; then
        echo "error: $base: gpg could not read the file" >&2
        status=1
        continue
    fi
    pubs="$(printf '%s\n' "$listing" | grep '^pub:' || true)"
    if [[ -z "$pubs" ]]; then
        echo "error: $base: no keys found in file" >&2
        status=1
        continue
    fi
    while IFS=: read -r kind _validity _bits _algo keyid _created expires _rest; do
        [[ "$kind" == "pub" ]] || continue
        if [[ -n "$expires" && "$expires" -le "$now" ]]; then
            echo "error: $base: key $keyid expired $(date -u -d "@$expires" +%Y-%m-%d)" >&2
            status=1
        fi
    done <<< "$pubs" 
done
shopt -u nullglob

if [[ "$status" -eq 0 ]]; then
    echo "No expired keys in $KEYS_DIR"
fi
exit "$status"
