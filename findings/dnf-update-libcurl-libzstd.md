# dnf upgrade breaks on Fedora libcurl needing libzstd 1.6

Issues #85 and #86. The canary failed `dnf upgrade` because Fedora's libcurl needs a newer libzstd than Azure Linux ships.

## Symptom

```
Problem 1: package libcurl-8.21.0-10.fc45.x86_64 from fedora45-updates requires libzstd(x86-64) >= 1.6.0, but none of the providers can be installed
error: dnf upgrade skipped packages:
```

## Root cause

- libzstd and zstd are clawed back to Azure Linux in every Fedora excludepkgs list. Azure ships libzstd 1.5.7.
- curl was not clawed back. Repo cost does not stop a higher version, so dnf picks Fedora's libcurl 8.21 over Azure's 8.15.
- Fedora's libcurl update requires `libzstd >= 1.6.0`, which the excludes hide. The update dangles.
- Same class as `findings/dnf-update-devel-libblkid-libmount.md`: a clawed library leaves a Fedora consumer with no valid provider.

## Fix

- Add `curl`, `libcurl`, `libcurl-devel`, and `libcurl-minimal` to the Fedora excludes in all four places: the live kickstart repo lines, `FEDORA_EXCLUDES` in `kiwi/config.sh`, `assets/yum.repos.d/azl-desktop-fedora.repo`, and `assets/yum.repos.d/azurelinux-desktop.repo`.
- Azure ships all four from its own curl source package, so dnf uses those.
- `scripts/check-fedora-excludes-consistency.sh` passes.

## Local proof

aarch64 installroot in a fedora:45 container, `dnf5 install curl libcurl` then `dnf5 upgrade curl libcurl`.

Old lists, even the install fails:

```
  - package libzstd-1.6.0-1.fc45.aarch64 from fedora45-updates is filtered out by exclude filtering
rc=1
```

New lists:

```
curl-8.15.0-18.azl4.aarch64
libcurl-8.15.0-18.azl4.aarch64
Nothing to do.
rc=0
```

## Revisit

- Drop curl from the excludes once Azure Linux ships libzstd 1.6 or later, if the project wants Fedora's curl again.
