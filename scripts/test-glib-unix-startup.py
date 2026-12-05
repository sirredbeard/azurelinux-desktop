"""Exercise the startup hook without installing it into the host Python."""

import runpy
import sys
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest.mock import Mock, patch

SHIM = Path(__file__).resolve().parents[1] / "assets/python/sitecustomize.py"


class StartupTest(unittest.TestCase):
    def run_hook(self, glib, split=None, error=None):
        require = Mock(side_effect=error)
        gi = SimpleNamespace(require_version=require, PyGIDeprecationWarning=Warning)
        repository = SimpleNamespace(GLib=glib, GLibUnix=split)
        with patch.dict(sys.modules, {"gi": gi, "gi.repository": repository}):
            runpy.run_path(str(SHIM))
        return require

    def test_native_signals_leave_split_typelib_unopened(self):
        native = SimpleNamespace(
            unix_signal_add=object(), unix_signal_add_full=object()
        )
        self.run_hook(native).assert_not_called()

    def test_partial_bindings_keep_native_enum_and_alias(self):
        class Split:
            signal_add = SimpleNamespace(get_symbol=lambda: "g_unix_signal_add_full")

            @property
            def PipeEnd(self):
                raise RuntimeError("enum already registered through GLib")

        split = Split()
        alias = object()
        glib = SimpleNamespace(unix_signal_add_full=alias, UnixPipeEnd=object())
        self.run_hook(glib, split)
        self.assertIs(glib.unix_signal_add, split.signal_add)
        self.assertIs(glib.unix_signal_add_full, alias)
        self.run_hook(glib, split).assert_not_called()

    def test_missing_optional_typelib(self):
        glib = SimpleNamespace()
        self.run_hook(glib, error=ValueError("Namespace GLibUnix not available"))
        self.assertFalse(hasattr(glib, "unix_signal_add"))


if __name__ == "__main__":
    unittest.main()
