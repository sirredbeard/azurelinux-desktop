#!/usr/bin/env bash
# Run the packaged daemon in its own network namespace, never on the host.
# Usage: CONTAINER_ENGINE=podman bash scripts/test-firewalld-container.sh
set -euo pipefail
cd "$(dirname "$0")/.."

"${CONTAINER_ENGINE:-docker}" run --rm -i --network=bridge --cap-add=NET_ADMIN \
    -v "$PWD:/src:ro" -w /src mcr.microsoft.com/azurelinux-beta/base/core:4.0 \
    bash -seu -o pipefail <<'TEST'
arch=$(uname -m)
mkdir /tmp/shim-repos
sed "s|/x86_64|/$arch|g" assets/yum.repos.d/azurelinux-desktop.repo > /tmp/shim-repos/desktop.repo
install -m0644 assets/pki/rpm-gpg/RPM-GPG-KEY-{azurelinux-4.0-primary,fedora-45-primary} /etc/pki/rpm-gpg/
dnf=(dnf5 -y --setopt=reposdir=/tmp/shim-repos --setopt=install_weak_deps=False --repo=azl-base)
"${dnf[@]}" install firewalld python3-gobject-base dbus-daemon nftables
target=$(python3 -sP -c 'import sysconfig; print(sysconfig.get_path("purelib", "rpm_prefix"))')
test ! -e "$target/sitecustomize.py"
install -m0644 assets/python/sitecustomize.py "$target/sitecustomize.py"
python3 -sP scripts/test-glib-unix-signals.py
rm "$target/sitecustomize.py"

"${dnf[@]}" --repo=fedora45 --repo=fedora45-updates upgrade glib2
rpm -q glib2 python3-gobject-base firewalld
for pkg in glib2 python3-gobject-base firewalld; do
    expected=azl
    if [[ $pkg == glib2 ]]; then expected='fc'; fi
    release=$(rpm -q --qf '%{RELEASE}' "$pkg")
    [[ $release == *."$expected"* ]] || { echo "unexpected $pkg release: $release" >&2; exit 1; }
done
python3 -sP -c 'from gi.repository import GLib; print("Signal binding without shim:", hasattr(GLib, "unix_signal_add"))'
install -m0644 assets/python/sitecustomize.py "$target/sitecustomize.py"
python3 -sP scripts/test-glib-unix-signals.py
rpm -V python3-libs

mkdir -p /run/dbus
dbus-uuidgen --ensure=/etc/machine-id
dbus-daemon --system --fork --nopidfile
firewalld --nofork --nopid --log-target=console &
daemon=$!
for _ in {1..30}; do
    if firewall-cmd --state 2>/dev/null; then break; fi
    kill -0 "$daemon"
    sleep 0.5
done
firewall-cmd --state
nft list chain inet firewalld filter_INPUT >/dev/null

# A runtime-only entry in the drop zone disappears when SIGHUP reloads the config.
query=(firewall-cmd --zone=drop --query-source=192.0.2.1/32)
firewall-cmd --zone=drop --add-source=192.0.2.1/32
"${query[@]}"
kill -HUP "$daemon"
for _ in {1..30}; do
    answer=$("${query[@]}") || test "$?" -eq 1
    if [[ $answer == no ]]; then break; fi
    sleep 0.5
done
[[ $answer == no ]]
nft list chain inet firewalld filter_INPUT >/dev/null
kill -TERM "$daemon"
timeout 15 tail --pid="$daemon" -f /dev/null
wait "$daemon"
tables=$(nft list tables)
if grep -Fxq 'table inet firewalld' <<<"$tables"; then
    echo 'firewalld left its nft table behind on stop' >&2
    exit 1
fi
echo "OK: $arch firewalld installed rules, reloaded on SIGHUP and stopped on SIGTERM"
TEST
