# Azure Linux Desktop: restore the pre-2.86 GLib/Gio unix API surface.
#
# GLib 2.86 removed the unix-specific symbols from the GLib-2.0 and
# Gio-2.0 typelibs. They live only in GLibUnix-2.0 and GioUnix-2.0 now.
# Upstream PyGObject teaches the GLib and Gio modules to fall back to
# the platform typelibs (Gio since 3.54.0, GLib since 3.55.3, MR 492).
# The image ships Azure Linux's PyGObject 3.54.5, which has the Gio
# fallback but not the GLib one, so GLib.unix_signal_add and friends
# are missing and firewalld dies at startup with:
#   AttributeError: 'gi.repository.GLib' object has no attribute
#   'unix_signal_add_full'
#
# This module runs at every Python startup (site.py imports
# sitecustomize when it is on sys.path). It copies the missing
# GLibUnix symbols into the GLib module under their pre-split names,
# the same mapping upstream uses. It does nothing when the symbols
# are already there. Remove this file when the image's PyGObject
# reaches 3.55.3 or later. See findings/firewalld-glib-unix-signal.md.
import warnings as _warnings


def _azl_glib_unix_compat():
    try:
        import gi

        gi.require_version("GLibUnix", "2.0")
        from gi.repository import GLib, GLibUnix
    except Exception:
        return
    with _warnings.catch_warnings():
        _warnings.simplefilter("ignore")
        for attr in dir(GLibUnix):
            if attr.startswith("_"):
                continue
            try:
                obj = getattr(GLibUnix, attr)
            except Exception:
                continue
            wrapper = attr
            symbol = None
            try:
                symbol = obj.get_symbol()
            except Exception:
                symbol = None
            if symbol and symbol.startswith("g_unix_"):
                wrapper = "unix_" + attr
            elif attr[0].isupper():
                wrapper = "Unix" + attr
            if hasattr(GLib, wrapper):
                continue
            try:
                setattr(GLib, wrapper, obj)
            except Exception:
                pass
        # g_unix_signal_add_full is annotated rename-to
        # g_unix_signal_add in the C library, so the generic copy above
        # restores unix_signal_add but not the _full name some callers
        # use directly. Upstream exposes the same alias.
        if not hasattr(GLib, "unix_signal_add_full") and hasattr(
            GLibUnix, "signal_add"
        ):
            try:
                GLib.unix_signal_add_full = GLibUnix.signal_add
            except Exception:
                pass


_azl_glib_unix_compat()
del _azl_glib_unix_compat
