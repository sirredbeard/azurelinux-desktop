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

- Ship `assets/python/sitecustomize.py`. Python imports `sitecustomize` at startup. When firewalld's signal names are missing, the hook copies GLibUnix functions and types onto GLib under their pre-split names and supplies the `_full` alias. It leaves working signal bindings alone and skips systems without PyGObject or the split typelib.
- This is the only delivery layer available. PyGObject 3.54's overrides directory is a fixed package path, and there is no PYGI_OVERRIDES_PATH before 3.55.
- Staged by every image path: the live kickstart %post (which also covers the disk images), the KIWI install template's chroot %post, and the canary Dockerfile. Each one asks the target python for the system site-packages with `sysconfig.get_path("purelib", "rpm_prefix")`. On Azure python that is `/usr/lib/python3.14/site-packages`, Fedora's `python3_sitelib`, owned by python3-libs.
- The canary carries firewalld and python3-gobject-base. `scripts/test-glib-unix-signals.py` checks the hook loaded from the system site-packages and delivers real SIGHUP and SIGTERM callbacks through GLib's main loop.
- `scripts/check-glib-unix-compat.sh` guards the staging in the Packaging Checks workflow.
- Removal condition: delete the shim, the installs, and the guard when the image's PyGObject reaches 3.55.3 or later. The shim no-ops on its own once the names exist, so leaving it in place past that point is harmless but pointless.
- Tracking Azure Linux: the canary test logs the python3-gobject-base version and prints a NOTE once it is 3.55.3 or later, so the removal does not depend on someone remembering. Azure Linux 4.0 ships glib2 2.86.5 with pygobject3 3.54.5, a pair that works. This project diverges only because the Fedora GNOME layer needs glib2 2.90.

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

## Why systemd or firewalld config cannot fix it

Decision: keep firewalld, as Azure Linux does, and carry the shim only until Azure's PyGObject catches up.

- The crash is in firewalld's own startup code, not its config. `src/firewall/server/server.py` (same in v2.3.2 and upstream main) calls `GLib.unix_signal_add` or falls back to `GLib.unix_signal_add_full` before the mainloop runs.
- The unit only runs `ExecStart=/usr/sbin/firewalld --nofork --nopid $FIREWALLD_ARGS`. No firewalld option or unit drop-in skips that call.
- Azure Linux enables firewalld by default (`90-default.preset`) and works, because Azure glib 2.86.5 still has the names. Fedora works because glib 2.90 pairs with PyGObject 3.58. Only this project's mix, Fedora glib2 with Azure PyGObject, breaks.
- firewalld and tuned are the only PyGObject consumers in the live package list. tuned does not use the split names.
- The one config-only path is dropping firewalld for `nftables.service` with a static ruleset. That loses zones, `firewall-cmd`, and NetworkManager zone binding, and leaves the upstream Azure default. Not done here.

## Local proof

Same container, same shipped mix, shim installed into the system site-packages:

- All of `unix_signal_add`, `unix_signal_add_full`, `unix_open_pipe`, `unix_set_fd_nonblocking`, `unix_fd_add_full`, `unix_signal_source_new`, `UnixPipe`, and `UnixPipeEnd` are present on GLib.
- Both signal calls return a source id > 0.
- firewalld's own hasattr branch takes the `unix_signal_add` path.
- One cost to know about: the shim imports gi at Python startup. In the container, python startup measured about 0.17 to 0.20s with the shim against 0.03 to 0.06s without. That is the price of fixing this at the Python layer, and it goes away with the removal condition above.

## Startup regression and test coverage

Issue #103. On the board's working GLib, the old shim loaded the same enum from two typelibs. Python printed the error but still exited 0:

```
Error in sitecustomize; set PYTHONVERBOSE for traceback:
RuntimeError: Unable to register enum 'PyGLibUnixPipeEnd'
sitecustomize loaded: False
```

The shim now checks the native signal names before opening GLibUnix. If only some bindings are present, it checks for the native type before looking up the split copy. The startup tests cover both cases and a missing optional typelib. Two tests fail on the old shim. Run `bash scripts/check-glib-unix-compat.sh` to repeat them, including startup without PyGObject.

On the board, the native functions, enum and warning filters stayed unchanged. Stock Azure and stock Fedora both dispatched signals with the hook installed. The hybrid x86_64 RPMs under QEMU user mode had neither name before installing the hook and dispatched both signals after. A copy under `/usr/local` failed the `-sP` probe as expected. QEMU user mode cannot open the netfilter socket, so use a native kernel for the daemon check.

Run `CONTAINER_ENGINE=podman bash scripts/test-firewalld-container.sh` for the daemon check. It uses signed distro packages and its own network namespace. The test checks the nft input chain, adds a runtime-only source to the drop zone, sends SIGHUP and checks that the source is gone. SIGTERM must exit cleanly and remove the table.

```
Signal binding without shim: False
OK: GLib dispatched SIGHUP and SIGTERM
OK: aarch64 firewalld installed rules, reloaded on SIGHUP and stopped on SIGTERM
```

The same check [passed on a native x86_64 runner](https://github.com/sirredbeard/azurelinux-desktop/actions/runs/47556518948):

```
OK: x86_64 firewalld installed rules, reloaded on SIGHUP and stopped on SIGTERM
```

Run Packaging Checks with `firewalld_smoke=true` to repeat it without publishing an image. For Python lint, run `ruff check --select E,F,I,B,BLE,S110,S112 assets/python/sitecustomize.py scripts/test-glib-unix-*.py` and `ruff format --check` on the same files.

## Not covered

These are package and daemon tests, not image boots. Check `systemctl is-active firewalld` and `nft list table inet firewalld` on a live boot and a fresh install.
