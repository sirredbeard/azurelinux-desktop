# Live-session dconf drop-in on disk images

Issue #92. The live-session dconf drop-in turns screen lock off, and it was landing on the disk images too.

## Symptom

- `assets/dconf/db/local.d/10-azl-live-session` sets `lock-enabled=false`, `idle-delay` 0, and `disable-lock-screen=true`.
- The file's own header says: "Installed systems do not stage this file."
- Verified in the running disk image built from main c34ba89: the file is present in `/etc/dconf/db/local.d/`.
- On the live ISO, never locking is the right call. On a disk image it means no screen lock by default for a real user account.

## Root cause

- The shared kickstart %post stages the file unconditionally:

```
install -m 0644 "$ASSETS"/dconf/db/local.d/10-azl-live-session \
    /etc/dconf/db/local.d/10-azl-live-session
```

- The disk images are built from that same kickstart with `livemedia-creator --make-disk`. The disk variant that `.github/workflows/build-live-iso.yml` renders only changes the bootloader line, the root partition line, and the growroot marker. Nothing removed the drop-in.
- The KIWI installer path never staged the file. This was a live-kickstart disk variant problem only.

## Fix

- The disk variant's appended %post now removes the file and recompiles the database:

```
rm -f /etc/dconf/db/local.d/10-azl-live-session
dconf update
```

- That %post runs after the shared kickstart's %post sections, so the shared staging still happens first and the removal wins.
- The live ISO is unchanged. It keeps the drop-in.
- `scripts/check-live-session-disk-gate.sh` guards the gate in the Packaging Checks workflow. It fails if the live kickstart stops staging the file, if the disk variant loses the removal or the `dconf update` after it, or if the KIWI path starts staging it.

## Local proof

Rendered the dconf sequence in a Fedora container with the shipped asset files:

- Compile a keyfile directory with both drop-ins: the compiled database contains `disable-lock-screen`.
- Remove `10-azl-live-session` and compile again: `disable-lock-screen` is gone, and `color-scheme` from `00-azl-desktop-defaults` is still there.
- The guard script passes on the fixed tree and fails with the removal line deleted.

## Not covered

- A disk image built in Actions still has to confirm the file is absent on the real artifact. The guard is static, and the container proof covers the dconf mechanics, not the full `livemedia-creator` build.
- Installing to a disk from the live ISO is a separate path. This fix covers the `--make-disk` images, which is what the issue filed.
