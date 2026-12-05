# firewalld dead at boot: GLib.unix_signal_add_full

Issue #91. firewalld is enabled and inactive at boot, and the nft ruleset is empty.

## Symptom

- firewalld logs `ERROR: Exception AttributeError: 'gi.repository.GLib' object has no attribute 'unix_signal_add_full'` and exits.
- `systemctl is-enabled firewalld` says enabled. `is-active` says inactive. It does not show in `systemctl --failed`.
- Verified on the live image from main c34ba89, and reproduced on an installed system. Same failure both places.

## Root cause

- GLib 2.86 split the unix-specific APIs out of the GLib and Gio typelibs. They live only in GLibUnix-2.0 and GioUnix-2.0 now.
- Language bindings have to re-export the split names. Upstream PyGObject did it for Gio in 3.54, and for GLib in 3.55.3 (GNOME pygobject MR 492, 'overrides/GLib: Add wrappers for GLibUnix split'). That change also adds `unix_signal_add_full` as an alias of `GLibUnix.signal_add`.
- The C function `g_unix_signal_add_full` is annotated `(rename-to g_unix_signal_add)`, so introspection only ever exposes it as `GLib.unix_signal_add`. There is no `_full` name in any typelib.
- firewalld 2.3.2 `server.py` handles this: it uses `GLib.unix_signal_add` when present and falls back to `GLib.unix_signal_add_full`. In the shipped image neither name exists, so the fallback raises the filed AttributeError.
- The shipped mix is what strands it. From `findings/live-package-list.txt` on main: firewalld-2.3.2-4.azl4, glib2-2.90.1-1.fc45, gobject-introspection-1.84.0-6.azl4, python3-gobject-base-3.54.5-7.azl4, python3-3.14.10-7.azl4. Fedora glib2 wins because glib2 is not in FEDORA_EXCLUDES. PyGObject stays on Azure 3.54.5 because pygobject is excluded. GLib 2.90's typelibs have no unix names on GLib, and 3.54.5 does not re-export them.

## Reproduction

In a fedora:45 aarch64 container with the exact shipped mix (glib2-2.90.1-1.fc45, python3-gobject-base-3.54.5-7.azl4, firewalld-2.3.2-4.azl4):

- `hasattr(GLib, "unix_signal_add")` is False.
- `hasattr(GLib, "unix_signal_add_full")` is False.
- GLibUnix-2.0.typelib is on disk. The names exist, just not on GLib.

## Options ruled out

- Fedora's PyGObject 3.58.1 works with Fedora glib2 (both names present), but it requires python(abi) = 3.15. The image keeps Azure python 3.14 on purpose, and Azure python3-firewall requires python(abi) = 3.14. dnf refuses the mix.
- Fedora firewalld 2.5.2 hits the same python(abi) wall.
- Clawing glib2 back to Azure is not viable. Fedora desktop packages require the newer glib: `ibus-libs-1.5.35-2.fc45 requires glib2 >= 2.90`, and the GA build requires >= 2.89. Azure glib is 2.86.5.
- Azure glib 2.86.5 with Azure PyGObject 3.54.5 does expose the names (its 2.86 typelib still carries them), but no image path solves that pairing. Live, disk, and KIWI installed targets all pull Fedora glib2 2.90.1, which is why the failure reproduces on an installed system too.
- Patching firewalld's `server.py` in %post edits a package-owned file, breaks rpm verify, and fixes one app. Any PyGObject consumer that touches the split names breaks the same way.
- Rebuilding PyGObject as a project RPM to carry the upstream fix is a bigger maintenance surface than the defect warrants.
- Dropping firewalld for raw nftables is out of scope for this issue.

## Fix

- Ship `assets/python/sitecustomize.py`. Python imports `sitecustomize` at startup, and the file mirrors upstream MR 492: it copies the missing GLibUnix functions and types onto GLib under their pre-split names, and adds the explicit `unix_signal_add_full = GLibUnix.signal_add` alias. It no-ops when the names already exist, and it is wrapped so a failure never breaks Python startup.
- This is the only delivery layer available. PyGObject 3.54's overrides directory is a fixed package path, and there is no PYGI_OVERRIDES_PATH before 3.55.
- Staged by every image path: the live kickstart %post (which also covers the disk images), the KIWI install template's chroot %post, and the canary Dockerfile. Each one asks the target python for the system site-packages with `sysconfig.get_path("purelib", "rpm_prefix")`. On Azure python that is `/usr/lib/python3.14/site-packages`, Fedora's `python3_sitelib`, owned by python3-libs.
- The canary pkglist gains firewalld and python3-gobject-base, and `scripts/test-canary-container.sh` probes that both names exist at runtime.
- `scripts/check-glib-unix-compat.sh` guards the staging in the Packaging Checks workflow.
- Removal condition: delete the shim, the installs, and the guard when the image's PyGObject reaches 3.55.3 or later. The shim no-ops on its own once the names exist, so leaving it in place past that point is harmless but pointless.

## First fix never loaded (issue #98)

- The first version installed the shim into the default `sysconfig` purelib, `/usr/local/lib/python3.14/site-packages`. That is wrong for firewalld.
- `/usr/sbin/firewalld` starts with `#!/usr/bin/python3 -sP`. Azure python carries Fedora's site.py change, so `/usr/local` site-packages is only added when user site is on, and `-s` turns it off. It is also skipped when the directory is missing.
- The KIWI --nochroot glob `/mnt/sysroot/usr/local/lib/python3.*` matched nothing on a fresh target, so installed systems never got the file at all.
- The canary probe ran plain `python3 -c`, which still sees `/usr/local`, so CI passed while firewalld kept dying.
- Python documents `sitecustomize` as a file the admin drops in site-packages (docs.python.org `site` module). Debian ships its system hook the same way. The system site-packages is on `sys.path` under `-s`, `-sP`, `-I`, and `-E`. Only `-S` skips it, and firewalld does not use that.

Probe in an aarch64 installroot with the shipped mix, shim at `/usr/local`:

```
flags[]: ['/usr/local/lib/python3.14/site-packages'] True True
flags[-s]: [] False False
flags[-sP]: [] False False
== firewalld server import path:
fallback
```

Same root, shim at the `rpm_prefix` site-packages, real firewalld in a privileged container:

```
== firewalld without shim:
exit=0
== firewalld with shim:
exit=124 (still running at timeout, reached mainloop)
== -sP probe (canary command)
OK
rpmV-clean
```

- The canary probe now runs `python3 -sP -c`, the same flags as firewalld.
- `scripts/check-glib-unix-compat.sh` now fails if any path stages under `/usr/local` or does not use `rpm_prefix`.

## Local proof

Same container, same shipped mix, shim installed into the system site-packages:

- All of `unix_signal_add`, `unix_signal_add_full`, `unix_open_pipe`, `unix_set_fd_nonblocking`, `unix_fd_add_full`, `unix_signal_source_new`, `UnixPipe`, and `UnixPipeEnd` are present on GLib.
- Both signal calls return a source id > 0.
- firewalld's own hasattr branch takes the `unix_signal_add` path.
- One cost to know about: the shim imports gi at Python startup. In the container, python startup measured about 0.17 to 0.20s with the shim against 0.03 to 0.06s without. That is the price of fixing this at the Python layer, and it goes away with the removal condition above.

## Not covered

- No full image build ran for this fix. The container repro uses the exact shipped package mix, and the canary probe covers the runtime assertion in CI. A live image boot with firewalld active is still the end-to-end confirmation.
