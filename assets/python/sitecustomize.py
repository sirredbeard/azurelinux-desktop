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
# Only load GLibUnix if firewalld's signal bindings are missing.
# Older typelibs can expose the same enum through both namespaces.
# See findings/firewalld-glib-unix-signal.md for the removal check.
import warnings as _warnings


def _azl_glib_unix_compat():
    try:
        import gi
        from gi.repository import GLib
    except ImportError:
        return
    with _warnings.catch_warnings():
        _warnings.simplefilter("ignore", gi.PyGIDeprecationWarning)
        if hasattr(GLib, "unix_signal_add") and hasattr(GLib, "unix_signal_add_full"):
            return
        try:
            gi.require_version("GLibUnix", "2.0")
            from gi.repository import GLibUnix
        except (ValueError, ImportError):
            return
        for attr in dir(GLibUnix):
            if attr.startswith("_"):
                continue
            if attr[0].isupper():
                wrapper = "Unix" + attr
                if not hasattr(GLib, wrapper):
                    setattr(GLib, wrapper, getattr(GLibUnix, attr))
            else:
                obj = getattr(GLibUnix, attr)
                get_symbol = getattr(obj, "get_symbol", None)
                wrapper = (
                    "unix_" + attr
                    if get_symbol and get_symbol().startswith("g_unix_")
                    else attr
                )
                if not hasattr(GLib, wrapper):
                    setattr(GLib, wrapper, obj)
        if not hasattr(GLib, "unix_signal_add_full") and hasattr(
            GLib, "unix_signal_add"
        ):
            GLib.unix_signal_add_full = GLib.unix_signal_add


_azl_glib_unix_compat()
del _azl_glib_unix_compat
