#!/usr/bin/env bash
# check-glib-unix-compat.sh
#
# Purpose: Fail if the GLib unix-signal compat shim (issue #91) is
#   missing from any image path. GLib 2.86 split the unix APIs into
#   GLibUnix, the shipped PyGObject 3.54 does not re-export them on
#   GLib, and firewalld dies at startup on the missing
#   GLib.unix_signal_add_full. assets/python/sitecustomize.py restores
#   the pre-split names at Python startup. The live kickstart, the
#   KIWI install template, and the canary image all have to stage it,
#   and the canary has to carry the packages the runtime probe needs.
#   See findings/firewalld-glib-unix-signal.md. Remove this check
#   with the shim when the image's PyGObject reaches 3.55.3.
# Usage:   ./scripts/check-glib-unix-compat.sh
# Needs:   bash, grep, python3
# CI:      Yes. Packaging Checks workflow.

set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."
status=0

fail() {
    echo "error: $1" >&2
    status=1
}

asset="assets/python/sitecustomize.py"

# The shim itself, with the markers that make it the #91 shim.
grep -q 'GLibUnix' "$asset" \
    || fail "$asset does not reference GLibUnix"
grep -q 'unix_signal_add_full' "$asset" \
    || fail "$asset does not restore unix_signal_add_full"

# Every image path stages it.
grep -q 'python/sitecustomize.py' kickstart/azurelinux-desktop-live.ks \
    || fail "kickstart/azurelinux-desktop-live.ks does not install the shim"
grep -q 'python/sitecustomize.py' kiwi/azl-install.ks.in \
    || fail "kiwi/azl-install.ks.in does not install the shim"
grep -q 'python/sitecustomize.py' containers/canary/Dockerfile \
    || fail "containers/canary/Dockerfile does not install the shim"

# firewalld runs as python3 -sP, and -s drops the /usr/local purelib
# from sys.path. Every path has to use the system site-packages
# (the rpm_prefix scheme), never the default purelib.
for f in kickstart/azurelinux-desktop-live.ks kiwi/azl-install.ks.in \
    containers/canary/Dockerfile; do
    grep -q 'get_path("purelib", "rpm_prefix")' "$f" \
        || fail "$f does not stage the shim into the rpm_prefix site-packages"
    if grep -q -e 'get_path("purelib"))' -e '/usr/local/lib/python' "$f"; then
        fail "$f stages the shim under /usr/local, which python3 -s skips"
    fi
done

# The canary carries the pair that broke, and the probe asserts the
# restored names at runtime.
grep -qx 'firewalld' assets/canary/pkglist.txt \
    || fail "assets/canary/pkglist.txt does not list firewalld"
grep -qx 'python3-gobject-base' assets/canary/pkglist.txt \
    || fail "assets/canary/pkglist.txt does not list python3-gobject-base"
grep -Fq 'python3 -sP /usr/local/bin/test-glib-unix-signals.py' scripts/test-canary-container.sh \
    || fail "scripts/test-canary-container.sh does not probe with firewalld's -sP flags"

# System Python must still start in environments without PyGObject.
python3 -I -S "$asset" || fail "shim fails without site-packages"
python3 -I -S scripts/test-glib-unix-startup.py || fail "shim startup tests failed"

if [ "$status" -eq 0 ]; then
    echo "glib unix compat shim: ok"
fi
exit "$status"
