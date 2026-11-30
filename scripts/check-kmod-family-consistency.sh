#!/usr/bin/env bash
# check-kmod-family-consistency.sh
#
# Purpose: Fail if the desktop kmod family lists drift between
#   scripts/build-desktop-kmods.sh and
#   .github/workflows/publish-desktop-kmods.yml. The family set is
#   hand-synced in three places: the build script's run_stage calls,
#   the workflow's family matrix (the all='[...]' list), and the
#   workflow's input validation set (the python allowed = {...}).
#   The conf-only family set is hand-synced in two more: the build
#   script's $WORKDIR/<family>/.conf-only payload checks and the
#   workflow validator's conf-only branch. Drift reproduces the
#   PR #69 failure shape: a family the build script treats as
#   conf-only fails the workflow's .ko validation, or a matrix
#   family has no stage to build it.
# Usage:   ./scripts/check-kmod-family-consistency.sh
# Needs:   bash, grep, sed, sort, diff
# CI:      Runs in the Packaging Checks workflow on kmod build and
#          publish workflow changes. Also run it from local
#          preflight before pushing kmod changes.

set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."

BUILD=scripts/build-desktop-kmods.sh
WF=.github/workflows/publish-desktop-kmods.yml

fail() { echo "error: $*" >&2; exit 1; }

# Canonical family set from the workflow matrix list.
matrix=$(grep -o "all='\[.*\]'" "$WF" | grep -o '"[a-z0-9-]*"' | tr -d '"' | sort -u)
[[ -n "$matrix" ]] || fail "could not extract the family matrix list from $WF"

# The workflow's validation set adds the two legacy aliases
# (iwlwifi for intel, usb-storage for storage); drop them before
# comparing so the canonical sets must match.
allowed=$(sed -n '/allowed = {/,/}/p' "$WF" | grep -o '"[a-z0-9-]*"' | tr -d '"' \
    | grep -vx -e iwlwifi -e usb-storage | sort -u)
[[ -n "$allowed" ]] || fail "could not extract the allowed family set from $WF"

# Stage set from the build script. 'package' is the packaging
# stage, not a family. Map the legacy aliases to canonical names.
stages=$(grep -o 'run_stage [a-z0-9-]*' "$BUILD" | awk '{print $2}' \
    | grep -vx package | sed -e 's/^iwlwifi$/intel/' -e 's/^usb-storage$/storage/' | sort -u)
[[ -n "$stages" ]] || fail "could not extract run_stage families from $BUILD"

if [[ "$matrix" != "$allowed" ]]; then
    echo "family matrix list and validation set drift:" >&2
    diff <(echo "$matrix") <(echo "$allowed") >&2 || true
    fail "family matrix != validation set in $WF"
fi
if [[ "$matrix" != "$stages" ]]; then
    echo "family matrix list and build script stages drift:" >&2
    diff <(echo "$matrix") <(echo "$stages") >&2 || true
    fail "family matrix in $WF != run_stage families in $BUILD"
fi

# Conf-only families: the build script's policy payload checks name
# them as $WORKDIR/<family>/.conf-only; the workflow validator
# names them in its conf-only branch condition.
conf_build=$(grep -o 'WORKDIR/[a-z0-9-]*/\.conf-only' "$BUILD" \
    | sed -e 's|WORKDIR/||' -e 's|/\.conf-only||' | sort -u)
[[ -n "$conf_build" ]] || fail "could not extract conf-only families from $BUILD"
conf_wf=$(grep '"\$FAMILY" == "' "$WF" | grep -o '"\$FAMILY" == "[a-z0-9-]*"' \
    | sed -e 's/.*== "//' -e 's/"//' | sort -u)
[[ -n "$conf_wf" ]] || fail "could not extract conf-only families from $WF"
if [[ "$conf_build" != "$conf_wf" ]]; then
    echo "conf-only family sets drift:" >&2
    diff <(echo "$conf_build") <(echo "$conf_wf") >&2 || true
    fail "conf-only families in $BUILD != validator branch in $WF"
fi

echo "kmod family lists in sync (matrix, validation set, stages, conf-only)."
