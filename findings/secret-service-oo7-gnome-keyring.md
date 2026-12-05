# Secret Service race: oo7-daemon vs gnome-keyring

Issues #88 and #90. Two Secret Service providers ship, oo7-daemon and gnome-keyring, and they race for `org.freedesktop.secrets`. When oo7 wins, apps cannot store secrets.

## Symptom

- oo7 wins: it creates a locked Login collection. Unlock fails with `CLI prompter failed: org.freedesktop.DBus.Error.NameHasNoOwner`. No dialog appears.
- gnome-keyring wins: the empty-unlock helper does not reliably run from autostart under GNOME 51. gnome-session logs `sets X-GNOME-Autostart-Phase, but gnome-session no longer manages session services`.

## Why oo7-daemon is installed

It is not optional. The chain on the Fedora repo is:

```
gdm requires pam_oo7
pam_oo7 requires oo7-daemon
xdg-desktop-portal-gnome requires oo7-portal
oo7-portal requires oo7-daemon
```

- Fedora is moving to oo7. Its oo7 spec carries `Obsoletes: gnome-keyring < 51`.
- github-desktop requires gnome-keyring and libsecret, not oo7. The desktop's PAM and unlock helper are built around gnome-keyring.
- Removing oo7-daemon would mean dropping gdm, so it stays installed and its user service is masked instead.

## Fix

- Live kickstart (#93): `systemctl --global mask oo7-daemon.service`. oo7-portal stays.
- Live kickstart (#93): the helper also runs from `azl-keyring-empty-unlock.service`, a user unit with `ConditionUser=liveuser`.
- KIWI installed target (#99): the same global mask. It was missing after #93, so installed systems still raced.
- The old sed into `/etc/pam.d/gdm-autologin` never ran. gdm ships its PAM files in `/usr/lib/pam.d`, and they already carry both lines:

```
-auth       optional      pam_gnome_keyring.so
-auth       optional      pam_oo7.so
-session    optional      pam_gnome_keyring.so auto_start
-session    optional      pam_oo7.so auto_start
```

- #93 dropped the dead block from the live kickstart. The KIWI template had a copy of it, now removed too.

## Revisit

- If the project ever moves to oo7 as the only provider, drop the mask and the gnome-keyring helper together. That needs a working oo7 prompter in the image first.
