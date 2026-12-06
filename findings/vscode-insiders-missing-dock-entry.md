# VS Code Insiders is missing from the GNOME dock

**Status:** reproduced in the published live ISO. The application opens;
the configured favorite points to an old desktop-file name.

The live ISO rebuilt by Actions run 47558243755 ships
`code-insiders-1.150.0-1796405814.el8`. Its desktop file is
`/usr/share/applications/com.microsoft.VSCodeInsiders.desktop`.
The shared dconf defaults and the live-session patch still name
`code-insiders.desktop`.

## Evidence

```
$ gtk-launch code-insiders
gtk-launch: no such application code-insiders
```

The old ID is present in `org.gnome.shell favorite-apps`, but not in
`/usr/share/applications`. The dock omits the editor.
Launching `code-insiders` from a GNOME terminal opens its welcome screen.

## Fix

The installed-system defaults and live-session override now use
`com.microsoft.VSCodeInsiders.desktop`. The ARM kickstart generator still
replaces the full dock list with its Chromium layout.

The in-guest regression check reads the system dconf defaults and fails if
any favorite has no desktop file in `/usr/share/applications` or the
system Flatpak export directory.

GNOME documents favorites as desktop-file IDs:
[favorite applications](https://help.gnome.org/system-admin-guide/desktop-favorite-applications.html).
Microsoft's [RPM template](https://github.com/microsoft/vscode/blob/main/resources/linux/rpm/code.spec.template)
uses its desktop-name build variable, not a promise that the filename
matches the executable. The
[desktop-entry specification](https://specifications.freedesktop.org/desktop-entry/latest-single/)
recommends reverse-DNS names.

For SSH-launched GUI tests, inherit the graphical session's environment,
including XAUTHORITY. Setting DISPLAY alone produced an authorization error
in this test; that was a harness error, not an application failure.
