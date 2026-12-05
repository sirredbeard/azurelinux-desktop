# USB devices lost across suspend: power/persist off on Azure x86_64 kernel

Issue #89. USB devices do not survive a lost USB power session across suspend, because USB persist is off by default on the Azure Linux x86_64 kernel.

## Root cause

- Azure Linux's x86_64 kernel config leaves `CONFIG_USB_DEFAULT_PERSIST` unset. Its aarch64 config and Fedora's configs set it to `y`.
- With it unset, each device's `power/persist` starts at 0. See the kernel's `Documentation/driver-api/usb/persist.rst`.
- The project uses Azure's kernel, so changing the config is not an option here.

## Fix

- `assets/udev/99-azurelinux-desktop-usb-persist.rules` sets persist on at add time, the userspace form the kernel doc describes:

```
ACTION=="add", SUBSYSTEM=="usb", TEST=="power/persist", ATTR{avoid_reset_quirk}!="1", ATTR{power/persist}="1"
```

- Devices flagged with `avoid_reset_quirk` keep the kernel default.
- Staged by the live kickstart (#93, also covers the disk images), the KIWI installed target (#99), and the canary. The canary test checks the rule is present.

## Check

- `udevadm verify` passes on the rule.
- On a running system, each device without `avoid_reset_quirk=1` should show `power/persist` as 1:

```
for d in /sys/bus/usb/devices/*; do [ -e "$d/power/persist" ] || continue; [ "$(cat "$d/avoid_reset_quirk" 2>/dev/null)" = 1 ] && continue; echo "$d $(cat "$d/power/persist")"; done
```

- A 0 on a quirked device, or one a user turned off later, is expected.
- Drop the rule if Azure Linux ever sets `CONFIG_USB_DEFAULT_PERSIST=y` on x86_64.
